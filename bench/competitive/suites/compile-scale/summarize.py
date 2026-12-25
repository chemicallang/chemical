#!/usr/bin/env python3
"""Generate results/compile-baseline/summary.md from compile-scale receipts."""
from __future__ import annotations

import argparse
import glob
import json
from datetime import datetime, timezone
from pathlib import Path

SUITE_DIR = Path(__file__).resolve().parent
COMPETITIVE_DIR = SUITE_DIR.parents[1]
DEFAULT_RESULTS = COMPETITIVE_DIR / "results" / "compile-baseline"
ARM_ORDER = ["chemical-llvm", "chemical-tcc", "cargo"]
WORKFLOW_ORDER = [
    "cold-check", "warm-noop-check", "leaf-body-edit-check", "mid-body-edit-check",
    "comment-edit-check", "signature-break-check", "cold-dev-build",
    "leaf-dev-build", "mid-body-edit-dev-build", "warm-noop-dev-build",
    "cold-release-build", "warm-noop-test", "cold-load", "leaf-single-test",
]
SCALE_ORDER = ["small", "medium", "large"]


def load(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def fmt(v, digits=2):
    if v is None:
        return "—"
    if isinstance(v, float):
        return f"{v:,.{digits}f}"
    return str(v)


def receipt_table(scale: str, arm: str, receipts: dict, targets: dict) -> list[str]:
    bars = targets.get("suites", {}).get("compile-scale", {}).get("workloads", {})
    lines = [
        f"#### `{scale}` / `{arm}`",
        "",
        "| Workflow | Status | n | Median ms | Min–max ms | Peak RSS MiB | Target ms | Ratio to target | Research recorded (not same-host) | Parity |",
        "|---|---|---:|---:|---:|---:|---:|---:|---|---|",
    ]
    for w in WORKFLOW_ORDER:
        r = receipts.get((scale, arm, w))
        if not r:
            continue
        meas = (r.get("measurements") or {}).get(arm) or {}
        med = meas.get("median_ms")
        lo, hi = meas.get("min_ms"), meas.get("max_ms")
        rss = meas.get("peak_rss_mib_max")
        te = r.get("target_evaluation") or {}
        tgt = te.get("chemical_target_ms")
        ratio = te.get("ratio_to_target")
        rec = bars.get(w, {}).get("recorded") or {}
        rec_s = ", ".join(f"{k}={v}" for k, v in rec.items()) if rec else "—"
        parity = r.get("parity") or {}
        pstr = "ok" if parity.get("ok") else ("—" if parity.get("ok") is None else "FAIL")
        lines.append(
            f"| `{w}` | {r.get('status')} | {meas.get('samples_ms') and len(meas.get('samples_ms')) or 0} | "
            f"{fmt(med)} | {fmt(lo)}–{fmt(hi)} | {fmt(rss)} | {fmt(tgt, 0)} | "
            f"{fmt(ratio, 2) if ratio is not None else '—'} | {rec_s} | {pstr} |"
        )
    lines.append("")
    return lines


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default=str(DEFAULT_RESULTS))
    ns = ap.parse_args()
    res = Path(ns.results)
    targets_path = COMPETITIVE_DIR / "targets.json"
    targets = load(targets_path) if targets_path.exists() else {}
    receipts = {}
    for p in sorted((res / "receipts").rglob("*.json")):
        r = load(p)
        key = (r.get("scale"), r.get("variant"), r.get("workload"))
        receipts[key] = r
    host = load(res / "host.json") if (res / "host.json").exists() else {}
    env = host.get("environment", {})
    tools = host.get("toolchains", {})
    compilers = host.get("compilers", {})
    manifests = {}
    for p in sorted((res / "manifests").glob("*.json")):
        m = load(p)
        manifests[(m["scale"], m["language"])] = m

    lines = []
    lines += [
        "# Compile-scale baseline (P0.8, exploratory)",
        "",
        f"Generated: {datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}",
        "",
        "**Tier: `exploratory` — not a market claim.** Blood v0.0.17 and Go 1.27.4",
        "are unavailable on this host; clang-23 is unavailable (compile-scale is",
        "compiler-driven, no C reference arm); host cargo/rustc is 1.96.0, not the",
        "research reference 1.100.1. Runs were not CPU-pinned (compiler/Cargo default",
        "parallelism on all allowed vCPUs), and host load sometimes exceeded 0.5.",
        "Target bars from `bench/competitive/targets.json` are goals, not results.",
        "No target is claimed as met for a release; ratios are shown only as gap",
        "diagnostics.",
        "",
        "## Host and toolchains",
        "",
        f"- Host fingerprint: `{env.get('host_fingerprint_sha256')}`",
        f"- CPU: {env.get('cpu_model', env.get('cpu'))} — {env.get('vcpus')} vCPUs; allowed CPUs {env.get('affinity_allowed')}",
        f"- OS/kernel: {env.get('os')} / {env.get('kernel')}",
        f"- Load (1m): start {env.get('load_1m_start')}, recorded max in receipts varies (see receipts)",
        f"- Chemical LLVM compiler: `{compilers.get('chemical-llvm', {}).get('path')}` — {compilers.get('chemical-llvm', {}).get('version')} — sha256 `{compilers.get('chemical-llvm', {}).get('binary_sha256')}`",
        f"- Chemical TCC compiler: `{compilers.get('chemical-tcc', {}).get('path')}` — {compilers.get('chemical-tcc', {}).get('version')} — sha256 `{compilers.get('chemical-tcc', {}).get('binary_sha256')}`",
        f"- Rust/Cargo: {tools.get('rustc', {}).get('version')}; {tools.get('cargo', {}).get('version')} (host fallback; reference pin 1.100.1)",
        f"- Blood: **unavailable** ({tools.get('blood', {}).get('reason', 'not on PATH')})",
        f"- Go: **unavailable** ({tools.get('go', {}).get('reason', 'not on PATH')}) — Go generator/runner not run or faked",
        f"- clang: {tools.get('clang', {}).get('version')} (host fallback; pinned clang-23 unavailable)",
        "",
        "## Generator verification (deterministic, committed config only)",
        "",
        "Generator: `bench/competitive/suites/compile-scale/generator.py` —",
        f"sha256 `{load(res / 'config.json').get('generator', {}).get('sha256') if (res / 'config.json').exists() else 'unknown'}`.",
        "50 packages in a linear chain (`pkg_00` .. `pkg_49`); each package has",
        "`chemical.mod` + `src/entry.ch` + split function files (Chemical) or",
        "`Cargo.toml` + `src/lib.rs` + split function files (Rust). Strictly",
        "monomorphic `u64` functions; no generics, traits, macros or async. Salt:",
        f"`{load(res / 'config.json').get('salt') if (res / 'config.json').exists() else 'unknown'}`.",
        "Large source trees are regenerated in `/var/tmp` scratch and not committed.",
        "",
        "| Scale | Language | Packages | Functions | Files/pkg | Funcs/pkg | Non-blank LOC | Total lines | Extra stmt lines | Source tree SHA-256 | Expected stdout SHA-256 |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---|---|",
    ]
    for scale in SCALE_ORDER:
        for lang in ("chemical", "rust"):
            m = manifests.get((scale, lang))
            if not m:
                continue
            lines.append(
                f"| {scale} | {lang} | {m['packages']} | {m['function_count']} | "
                f"{m['files_per_package']} | {m['functions_per_package']} | {m['non_blank_loc']:,} | "
                f"{m['total_source_lines']:,} | {m['extra_statement_lines']:,} | "
                f"`{m['source_tree_sha256']}` | `{m['expected_stdout_sha256']}` |"
            )
    lines += [
        "",
        "Counts are asserted by the generator at generation time (non-blank lines in",
        "`**/*.ch` for Chemical and `**/*.rs` for Rust; `.mod`/`Cargo.toml` excluded).",
        "Large = 1,045,000 non-blank LOC in both languages. Exact per-file hashes,",
        "edit targets and expected output live in `manifests/<scale>-<language>.json`.",
        "",
        "## Results by scale",
        "",
        "All measured receipts are retained under `receipts/`, raw per-run samples",
        "(wall, user/sys CPU, wait4 peak RSS, load before/after, hashes, edit/restore",
        "metadata) under `raw/`, and full compile logs under `logs/`. Every command",
        "is in each receipt's `artifacts.commands` and raw run `command`.",
        "Target bars in `targets.json` are defined for the **large** scale; ratios",
        "shown for small/medium are scale-normalized diagnostics only, not target",
        "comparisons. Large ran n=1 (exploratory); small/medium ran n=3.",
        "The large Chemical-arms invocation hit its 1800 s deadline before Cargo;",
        "Cargo large was then run in a separate 720 s invocation (logs/config files",
        "`config-large-chemical-arms.json`, `config-large-cargo.json`).",
        "",
    ]
    for scale in SCALE_ORDER:
        lines += [f"### {scale}", ""]
        for arm in ARM_ORDER:
            if any(k[0] == scale and k[1] == arm for k in receipts):
                lines += receipt_table(scale, arm, receipts, targets)

    # Unavailable / partial / error list.
    lines += ["## Unavailable, partial, timeout, and error items", ""]
    issues = []
    for key, r in sorted(receipts.items()):
        if r.get("status") != "ok":
            reason = None
            if r.get("unavailable"):
                reason = r["unavailable"].get("reason")
            if r.get("partial"):
                reason = r["partial"].get("reason")
            if r.get("error"):
                reason = r["error"]
            issues.append((key, r.get("status"), reason))
    if issues:
        for (scale, arm, w), status, reason in issues:
            lines.append(f"- `{scale}/{arm}/{w}` — **{status}**: {reason}")
    else:
        lines.append("- none")
    lines += [
        "",
        "- `blood` (v0.0.17) and `go` (1.27.4): **unavailable on host**; no Blood/Go",
        "  timings or comparisons were produced. `clang-23` is unavailable; no C arm.",
        "- `leaf-single-test`: **unavailable** by generator design (no test harness",
        "  emitted); `warm-noop-test` measures Chemical `--check --test` (test-mode",
        "  check) and Cargo `cargo test --workspace --no-run --offline`.",
        "- Self-build real-world corpus (`self-build-body-edit-check`,",
        "  `self-build-cold-load`): **not run in P0.8** (placeholder for later",
        "  Chemical self-build/std corpus work; synthetic-only is not enough for a",
        "  claim).",
        "",
        "## Checks, cache isolation, and parity",
        "",
        "- Every workflow used a fresh per-workflow workspace (hardlink copy of the",
        "  pristine generated tree) and isolated `HOME`/`TMPDIR`/`XDG_*` (and",
        "  `CARGO_HOME`/`CARGO_TARGET_DIR` for Cargo). Cold samples additionally",
        "  removed Chemical `app/build` or Cargo `target` and recreated fresh env",
        "  dirs per sample. Warm samples ran one unmeasured setup pass, then measured",
        "  on the retained workflow-local cache.",
        "- Edits were applied by atomic replacement with forwarded mtimes, restored",
        "  from the pristine tree after every sample, and the restored SHA-256 was",
        "  checked against baseline. Body edits swap a commutative `u64` add",
        "  (`x = x + y` → `x = y + x`; Rust `wrapping_add`); comment edits change the",
        "  file header comment only; signature-break adds an unused parameter to",
        "  `pkg_25_entry` without updating `pkg_26` and expects a non-zero diagnostic.",
        "- Build workflows execute the produced binary and compare stdout SHA-256 to",
        "  the manifest expected digest; all successful build samples matched.",
        "  `--check` workflows emit no binary, so their parity is compile success +",
        "  manifest expected digest; runtime checksum for body edits is verified by",
        "  the matching `leaf-dev-build` / `mid-body-edit-dev-build` workflows.",
        "- Signature-break checks succeeded as negative tests (non-zero exit with a",
        "  type/arity diagnostic) and are marked `parity.mode=expected_compile_failure`.",
        "- All receipts label `tier=exploratory`, `not-a-claim`, `claimed=false`,",
        "  `targets_met=false`, and `target_evaluation.met=false` (the raw",
        "  comparison is kept only in `bar_met_diagnostic`). No target bar is claimed met.",
        "",
        "## Key findings / honest gap vs research targets",
        "",
        "These are exploratory observations from the receipts above; see the tables",
        "for exact numbers and ratios.",
        "",
        "1. **Chemical `--check` has no persistent cache in this checkout.**",
        "   `LabBuildCompiler` sets `job_caching = !job->attrs.check_only` and the",
        "   per-module cache check only reuses a module when `has_changed == false`, so",
        "   `--check` re-parses/checks every module. Consequently `warm-noop-check`,",
        "   `leaf-body-edit-check`, `mid-body-edit-check`, `comment-edit-check` and",
        "   `warm-noop-test` are all roughly the full `cold-check` cost — far above the",
        "   20–60 ms research targets. This is the largest compile-scale gap.",
        "2. **Chemical dev-build cache works, and incremental edit builds are much",
        "   faster than checks on this synthetic chain.** Large `warm-noop-dev-build`",
        "   is ~222 ms (LLVM) / ~292 ms (TCC); leaf body-edit dev build is ~10.5 s",
        "   (LLVM) / ~14.0 s (TCC) vs the 600 ms target, and mid body-edit dev build",
        "   is ~71.4 s (LLVM) / ~38.3 s (TCC) vs the 2200 ms target. Cold builds are",
        "   dominated by parse/typecheck/codegen: large cold dev build ~137.9 s (LLVM)",
        "   / ~51.5 s (TCC) vs 30 s target; large cold release ~190.5 s (LLVM) /",
        "   ~43.2 s (TCC) vs 40 s target.",
        "3. **TCC vs LLVM backend tradeoff:** TCC checks are slightly faster and use",
        "   much less RSS (large check ~379 MiB TCC vs ~803 MiB LLVM); TCC cold builds",
        "   are several times faster than the LLVM debug compiler, while LLVM release",
        "   binaries are much smaller and codegen costs more. Both were measured; LLVM",
        "   `Compiler` is the primary arm.",
        "4. **Cargo has a real warm cache** (large warm-noop check ~94 ms, leaf edit",
        "   check ~383 ms, comment edit ~363 ms, mid edit recompiles the dependent half",
        "   of the chain ~6.43 s, warm test ~109 ms). Large Cargo cold dev build ~37.0 s",
        "   (1.23x target) and cold release ~31.6 s (0.79x target), but the host is",
        "   cargo/rustc 1.96.0, not the 1.100.1 reference, and this is exploratory",
        "   same-host baseline only — no claim.",
        "5. **No same-host Blood/Go comparison exists yet.** Missing toolchains are",
        "   recorded `unavailable`; no numbers were copied or extrapolated from the",
        "   research table. The research `recorded` column is reference-only.",
        "6. **Real-world corpus missing:** only the synthetic 50-package chain was",
        "   run. The plan requires a Chemical self-build/std/libs corpus before any",
        "   claim; that remains a placeholder.",
        "7. **No CPU pinning / load gate noise:** compiler and Cargo ran with default",
        "   parallelism on all 12 vCPUs; some samples exceeded the 0.5 load gate",
        "   (`config.load_ok=false` is preserved in receipts). This is exploratory",
        "   evidence, not claim-grade.",
        "",
        "## Validation / harness gaps",
        "",
        "- These receipts use the suite-local schema `chemical-compile-scale-baseline.v1`",
        "  (schema-like with all plan §3.3 fields: exploratory tier, versions, host",
        "  fingerprint, commands, samples/median/CI95/MAD, RSS, parity/checksum,",
        "  cache isolation, target evaluation, unavailable/partial flags).",
        "- `scripts/bench-prove.sh validate` only recognizes `schema=chemical-bench.v1`",
        "  and is single-workload/ABBA/rival-shaped; it does not model compile-scale",
        "  edit/cache workflows. The validation attempt and result are recorded in",
        "  `validate.txt`; compile-scale needs harness integration for claim-grade",
        "  validation (not done here; harness files were not modified).",
        "- `targets.json` has no `leaf-single-test` bar; its receipt is unavailable",
        "  with no measurements.",
        "- Generated trees are not committed; `/var/tmp` scratch paths in receipts are",
        "  ephemeral and regenerable from `generator.py` + manifest salt/hashes.",
        "",
    ]
    (res / "summary.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {res / 'summary.md'} ({len(receipts)} receipts)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

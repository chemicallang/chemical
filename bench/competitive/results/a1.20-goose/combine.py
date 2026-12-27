#!/usr/bin/env python3
"""Combine A1.20 Goose + Goose-evaluations suite-local results into root artifacts.

Exploratory only: writes results.json, raw_runs.json, rival_probes.json,
safe-audit.json, fixture_manifests.json and summary.md under this directory.
Never claims a target met and never fabricates rival numbers.
"""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SUITES = ["goose", "goose-evaluations"]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    suite_results = {}
    suite_raw = {}
    suite_probes = {}
    fixtures = {}
    safe_audit = {"schema": "chemical-a1.20-goose.safe-audit.v1", "suites": {}}
    for suite in SUITES:
        sdir = HERE / suite
        res_path = sdir / "results.json"
        results = json.loads(res_path.read_text())
        raw = json.loads((sdir / "raw_runs.json").read_text())
        probe = json.loads((sdir / "rival_probes.json").read_text())
        suite_results[suite] = results
        suite_raw[suite] = raw
        suite_probes[suite] = probe
        fixtures[suite] = json.loads((ROOT / "bench/competitive/suites" / suite / "fixtures/manifest.json").read_text())
        # verify integrity invariants
        for w, r in results["workloads"].items():
            if r.get("status") != "measured_exploratory":
                raise SystemExit(f"workload not measured: {suite}/{w}")
            if not r["parity"]["ok"]:
                raise SystemExit(f"parity failed: {suite}/{w}")
            if r["source_audit"]["unsafe_tokens"] != 0:
                raise SystemExit(f"unsafe tokens: {suite}/{w}")
            if not r["runtime_audit"]["allow_pthread"]["result"].get("ok"):
                raise SystemExit(f"runtime audit failed: {suite}/{w}")
            if r["targets"]["targets_met"] or results.get("claim"):
                raise SystemExit(f"unexpected claim: {suite}/{w}")
        safe_audit["suites"][suite] = {
            "template_safe_tier_audit": results["template_safe_tier_audit"],
            "workloads": {
                w: {
                    "source_audit": r["source_audit"],
                    "runtime_audit_allow_pthread": r["runtime_audit"]["allow_pthread"]["result"],
                    "runtime_audit_strict": r["runtime_audit"]["strict"]["result"],
                }
                for w, r in results["workloads"].items()
            },
            "totals": {
                "unsafe_tokens": sum(r["source_audit"]["unsafe_tokens"] for r in results["workloads"].values()),
                "ffi_tokens": sum(r["source_audit"]["ffi_tokens"] for r in results["workloads"].values()),
                "raw_tokens": sum(r["source_audit"]["raw_tokens"] for r in results["workloads"].values()),
                "asm_tokens": sum(r["source_audit"]["asm_tokens"] for r in results["workloads"].values()),
                "raw_text_unsafe_token_count": sum(r["source_audit"]["raw_text_unsafe_token_count"] for r in results["workloads"].values()),
                "runtime_clean_with_allow_pthread": sum(
                    1 for r in results["workloads"].values()
                    if r["runtime_audit"]["allow_pthread"]["result"].get("ok")),
                "workloads": len(results["workloads"]),
            },
        }

    combined = {
        "schema": "chemical-a1.20-goose.v1",
        "scope": "A1.20 Goose 16 workloads + 4 Goose evaluations",
        "tier": "exploratory",
        "workload_tier": "idiomatic-safe",
        "status": "exploratory",
        "claim": False,
        "targets_met": False,
        "labels": [
            "exploratory", "not-a-claim", "a1.20", "synthetic-representative-fixtures",
            "rivals-unavailable-or-not-measured",
        ],
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": suite_results["goose"]["commit"],
        "compiler": suite_results["goose"]["compiler"],
        "environment": suite_results["goose"]["environment"],
        "suites": {
            suite: {
                "results_json": str((HERE / suite / "results.json").relative_to(ROOT)),
                "results_sha256": sha256_file(HERE / suite / "results.json"),
                "summary_md": str((HERE / suite / "summary.md").relative_to(ROOT)),
                "raw_runs_json": str((HERE / suite / "raw_runs.json").relative_to(ROOT)),
                "rival_probes_json": str((HERE / suite / "rival_probes.json").relative_to(ROOT)),
                "results": suite_results[suite],
            }
            for suite in SUITES
        },
        "harness_validation": {
            "attempted": False,
            "reason": ("Suite-local exploratory results JSON used because rivals are unavailable/unmeasured; "
                       "harness run would produce unavailable-only receipts with no Chemical measurements. "
                       "No claim-grade receipt and no claim is produced."),
            "validator_command": "python3 bench/competitive/harness/run.py validate --receipts <receipts-dir> --host-policy current",
        },
        "limitations": [
            "All 20 fixtures are deterministic synthetic representative workloads, not upstream Goose inputs/corpora or exact full-scale Goose algorithms.",
            "Goose v2026.6 binary and expert rivals (n2/rapidyaml/jaq/yyjson) are unavailable/unmeasured on this host; probes recorded unavailable with minimum install commands; no rival timing/RSS/size fabricated.",
            "Python oracles are correctness references only, never rival timing claims.",
            "Shared host load exceeded 0.5 gate; exploratory only. targets.json bars are goals, never claimed met.",
            "Benchmark Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audits clean only with explicit --allow-pthread disclosure of unused std/environment pthread symbols.",
            "Peak RSS measured with /usr/bin/time -f %M child ru_maxrss (includes ~1.5 MiB time-wrapper floor) where available, else wait4 ru_maxrss.",
        ],
        "artifacts": {
            "results_json": str((HERE / "results.json").relative_to(ROOT)),
            "summary_md": str((HERE / "summary.md").relative_to(ROOT)),
            "raw_runs_json": str((HERE / "raw_runs.json").relative_to(ROOT)),
            "rival_probes_json": str((HERE / "rival_probes.json").relative_to(ROOT)),
            "safe_audit_json": str((HERE / "safe-audit.json").relative_to(ROOT)),
            "fixture_manifests_json": str((HERE / "fixture_manifests.json").relative_to(ROOT)),
        },
    }
    (HERE / "results.json").write_text(json.dumps(combined, indent=2, sort_keys=True) + "\n")
    (HERE / "raw_runs.json").write_text(json.dumps({
        "schema": "chemical-a1.20-goose.raw-runs.v1",
        "suites": suite_raw,
    }, indent=2, sort_keys=True) + "\n")
    (HERE / "rival_probes.json").write_text(json.dumps({
        "schema": "chemical-a1.20-goose.rival-probes.v1",
        "suites": suite_probes,
        "note": "Unavailable rivals carry no zero/fabricated timing/RSS/size values. Python oracles are correctness references, not rivals.",
    }, indent=2, sort_keys=True) + "\n")
    (HERE / "safe-audit.json").write_text(json.dumps(safe_audit, indent=2, sort_keys=True) + "\n")
    (HERE / "fixture_manifests.json").write_text(json.dumps({
        "schema": "chemical-a1.20-goose.fixture-manifests.v1",
        "suites": fixtures,
    }, indent=2, sort_keys=True) + "\n")

    # combined human summary
    lines = []
    lines.append("# A1.20 Goose 16 workloads + 4 evaluations — exploratory results\n")
    lines.append("> **STATUS: EXPLORATORY ONLY — NO CLAIM, NO TARGET BAR MET.** ")
    lines.append("> Goose v2026.6 and expert rivals are unavailable; fixtures are deterministic synthetic representative inputs; ")
    lines.append("> host load exceeded the claim-grade gate; Python oracles are correctness references, not rivals.\n")
    g = suite_results["goose"]
    ge = suite_results["goose-evaluations"]
    lines.append(f"- Commit: `{g['commit']['head']}` (head_dirty={g['commit']['head_dirty']})")
    lines.append(f"- Compiler: `{g['compiler']['path']}` sha256 `{g['compiler']['sha256']}` ({g['compiler']['version']})")
    lines.append(f"- Host: {g['environment']['cpu']}, {g['environment']['vcpus']} vCPUs, {g['environment']['os']}, kernel {g['environment']['kernel']}")
    lines.append(f"- CPU pin: `{g['environment']['cpu_pin']}`; load1m start/max goose `{g['environment']['load_1m_start']:.2f}`/`{g['environment']['load_1m_max']:.2f}`, evaluations `{ge['environment']['load_1m_start']:.2f}`/`{ge['environment']['load_1m_max']:.2f}` (load_ok=false)")
    lines.append("- Scope: whole process spawn-to-exit wall ms + `/usr/bin/time -f %M` peak RSS; 3 measured runs + 1 warmup per workload; `--mode release_fast --no-cache`; single-threaded; glibc allocator.")
    lines.append("- Parity: exact stdout equality with independent Python oracles on preflight + every timed run for all 20 workloads.")
    lines.append("- Safe-tier: 0 unsafe/FFI/raw/asm tokens across all benchmark Chemical sources and templates; runtime audits clean with explicit `--allow-pthread` disclosure of unused std/environment pthread symbols (linked libs only ld-linux/libc/vdso).\n")
    lines.append("## Goose 16 workloads (exploratory)\n")
    lines.append("| Workload | Fixture B | Median ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity stdout SHA-256 | Target ms (bar, not claim) |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---:|")
    order = ["sum","push","strlist","records","tree","interp","graph","words","particles","sexp","lru","scene","calc","bintrees","respond","blur"]
    for w in order:
        r = g["workloads"][w]
        m = r["measurements"]
        target = g["targets_source"]["workloads"][w]["chemical_target_ms"]
        lines.append(f"| `{w}` | {r['fixture']['bytes']} | {m['median_ms']:.3f} | {m['min_ms']:.3f}/{m['max_ms']:.3f} | "
                     f"{m['peak_rss_mib']:.2f} | {m['stripped_kib']:.1f} | {m['binary_bytes']} | {m['compile_ms']:.1f} | "
                     f"`{r['parity']['stdout_sha256']}` | {target} |")
    lines.append("\n## Goose evaluations 4 workloads (exploratory)\n")
    lines.append("| Workload | Fixture B | Median ms | Min/Max ms | Peak RSS MiB | Stripped KiB | Binary B | Compile ms | Parity stdout SHA-256 | Target ms (bar, not claim) |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---|---:|")
    for w in ["ninja-build-graph","yaml-tree","jq-core","json-tree"]:
        r = ge["workloads"][w]
        m = r["measurements"]
        target = ge["targets_source"]["workloads"][w]["chemical_target_ms"]
        lines.append(f"| `{w}` | {r['fixture']['bytes']} | {m['median_ms']:.3f} | {m['min_ms']:.3f}/{m['max_ms']:.3f} | "
                     f"{m['peak_rss_mib']:.2f} | {m['stripped_kib']:.1f} | {m['binary_bytes']} | {m['compile_ms']:.1f} | "
                     f"`{r['parity']['stdout_sha256']}` | {target} |")
    lines.append("\n## Rival / availability status\n")
    for suite in SUITES:
        for rv in suite_probes[suite].get("rivals", []):
            lines.append(f"- `{suite}` / `{rv['name']}` pinned `{rv['pinned']}`: **{rv['status']}** — {rv.get('reason')}")
    lines.append("\n## Safety audit totals\n")
    for suite in SUITES:
        t = safe_audit["suites"][suite]["totals"]
        lines.append(f"- `{suite}`: {t['workloads']} workloads, unsafe={t['unsafe_tokens']}, ffi={t['ffi_tokens']}, raw={t['raw_tokens']}, asm={t['asm_tokens']}, raw_text_unsafe={t['raw_text_unsafe_token_count']}, runtime_clean_with_allow_pthread={t['runtime_clean_with_allow_pthread']}/{t['workloads']}")
    lines.append("\n## Caveats / no-claims\n")
    for lim in combined["limitations"]:
        lines.append(f"- {lim}")
    lines.append("- Exact commands and raw samples: see `goose/results.json`, `goose/raw_runs.json`, `goose-evaluations/results.json`, `goose-evaluations/raw_runs.json` (compile/run commands and temp workdir paths retained verbatim).")
    lines.append("- Harness `bench-prove.sh` receipt validation not used: unavailable rivals would produce an unavailable-only receipt with no Chemical measurements; this suite-local exploratory JSON is not a claim-grade receipt.")
    lines.append("")
    (HERE / "summary.md").write_text("\n".join(lines))
    print("wrote combined results.json, raw_runs.json, rival_probes.json, safe-audit.json, fixture_manifests.json, summary.md")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

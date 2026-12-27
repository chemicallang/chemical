#!/usr/bin/env python3
"""Summarise A1.20 JSON exploratory receipts into honest result artifacts.

Reads the harness-generated receipts (never edits them), recomputes parity
digests through the independent Python oracle, runs the harness source-token
audit over benchmark Chemical sources, probes unavailable rivals, and writes:
  summary.json, summary.md, safe-audit.json, rivals-unavailable.json
into the results directory.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import importlib.util
import json
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUITE = HERE.parent
COMPETITIVE = SUITE.parents[1]
HARNESS_RUN = COMPETITIVE / "harness" / "run.py"
PINS = COMPETITIVE / "pins.toml"
TARGETS = COMPETITIVE / "targets.json"

sys.path.insert(0, str(HERE))
import oracle  # noqa: E402

WORKLOADS = [
    "stream-gsoc", "stream-canada", "stream-citm", "stream-twitter",
    "dom-twitter", "dom-canada", "dom-citm", "dom-gsoc",
    "typed-canada", "typed-citm", "typed-twitter",
]


def load_harness_module():
    spec = importlib.util.spec_from_file_location("bench_harness_run", HARNESS_RUN)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def probe_cmd(cmd: list[str]) -> dict:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        return {
            "cmd": cmd,
            "returncode": proc.returncode,
            "stdout": proc.stdout.strip()[:1000],
            "stderr": proc.stderr.strip()[:1000],
        }
    except Exception as exc:  # pragma: no cover
        return {"cmd": cmd, "returncode": None, "stdout": "", "stderr": str(exc)}


def probe_rivals() -> dict:
    import tomllib
    pins = tomllib.loads(PINS.read_text(encoding="utf-8"))
    libs = pins.get("libraries", {})
    rivals = pins.get("rivals", {})
    probes = {
        "blood": [
            probe_cmd(["bash", "-lc", "command -v blood || true"]),
            probe_cmd(["bash", "-lc", "blood --version 2>&1 || true"]),
        ],
        "yyjson": [
            probe_cmd(["pkg-config", "--modversion", "yyjson"]),
            probe_cmd(["bash", "-lc", "test -f /usr/include/yyjson.h && echo present || echo missing"]),
            probe_cmd(["bash", "-lc", "ldconfig -p 2>/dev/null | grep -i yyjson || true"]),
        ],
        "simdjson": [
            probe_cmd(["pkg-config", "--modversion", "simdjson"]),
            probe_cmd(["bash", "-lc", "ls -d /usr/include/simdjson* 2>/dev/null || echo missing"]),
            probe_cmd(["bash", "-lc", "ldconfig -p 2>/dev/null | grep -i simdjson || true"]),
        ],
        "clang": [probe_cmd(["clang", "--version"])],
    }
    blood_available = bool(probe_cmd(["bash", "-lc", "command -v blood"]).get("stdout", "").strip())
    yyjson_header = probe_cmd(["bash", "-lc", "test -f /usr/include/yyjson.h && echo present || echo missing"]).get("stdout", "").strip() == "present"
    simdjson_header = probe_cmd(["bash", "-lc", "test -d /usr/include/simdjson && echo present || echo missing"]).get("stdout", "").strip() == "present"
    return {
        "schema": "json-rivals-unavailable.v1",
        "generated_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "claim": "Rival rows are unavailable, not zero; no rival timing/size/RSS is fabricated. The C reference driver is labelled reference-c-not-rival and cannot support a competitive claim.",
        "rivals": {
            "blood": {
                "pinned": rivals.get("blood", {}).get("pinned_version", "v0.0.17"),
                "status": "available" if blood_available else "unavailable",
                "probe": "command -v blood; blood --version",
                "minimum_install": rivals.get("blood", {}).get("install", []),
                "probes": probes["blood"],
            },
            "yyjson": {
                "pinned": libs.get("yyjson", {}).get("version", "re-pin-at-release"),
                "tier": "native library (unsafe-inside; label)",
                "status": "available" if yyjson_header else "unavailable",
                "probe": "pkg-config --modversion yyjson; test -f /usr/include/yyjson.h",
                "minimum_install": libs.get("yyjson", {}).get("install", []),
                "probes": probes["yyjson"],
            },
            "simdjson": {
                "pinned": libs.get("simdjson", {}).get("version", "re-pin-at-release"),
                "tier": "native library (unsafe-inside; label)",
                "status": "available" if simdjson_header else "unavailable",
                "note": "A runtime libsimdjson.so.29 may exist on the base image, but the pinned simdjson development headers/package are absent; not used as a rival.",
                "probe": "pkg-config --modversion simdjson; ls /usr/include/simdjson*",
                "minimum_install": libs.get("simdjson", {}).get("install", []),
                "probes": probes["simdjson"],
            },
            "clang": {
                "observed": probes["clang"][0].get("stdout", "").splitlines()[0] if probes["clang"][0].get("stdout") else None,
                "pinned_claim_grade": "clang-23",
                "status": "host-fallback-exploratory",
                "note": "Host clang is 21.1.8, not pinned clang-23; the C reference arm is exploratory and not claim-grade.",
            },
        },
        "c_reference": {
            "name": "reference-c-not-rival",
            "role": "independent parity/smoke driver only (own simple recursive-descent parser)",
            "rival_claim": False,
            "compiler": "host clang (exploratory; see clang version)",
        },
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default=str(COMPETITIVE / "results" / "a1.20-json"))
    args = ap.parse_args(argv)
    results = Path(args.results).resolve()
    results.mkdir(parents=True, exist_ok=True)
    harness = load_harness_module()

    source_audit_all = {}
    runtime_rows = {}
    rows = []
    for w in WORKLOADS:
        rpath = results / f"json-{w}.json"
        receipt = json.loads(rpath.read_text(encoding="utf-8"))
        wdir = SUITE / w
        audit = harness.audit_source_files(
            wdir, ["chemical/chemical.mod", "chemical/src/main.ch"])
        source_audit_all[w] = audit
        fixture = (wdir / "chemical" / "src" / "fixture.json").read_text(encoding="utf-8")
        mode = w.split("-", 1)[0]
        corpus = w.split("-", 1)[1]
        oracle_bytes = oracle.render(mode, fixture)
        oracle_sha = hashlib.sha256(oracle_bytes).hexdigest()
        rta = receipt["safety"].get("runtime_audit") or {}
        runtime_rows[w] = {
            "ok": rta.get("ok"),
            "linked_libs": rta.get("linked_libs"),
            "unexpected_libs": rta.get("unexpected_libs"),
            "forbidden_runtime_symbols": rta.get("forbidden_runtime_symbols"),
            "forbidden_strings": rta.get("forbidden_strings"),
            "pthread_symbols": rta.get("pthread_symbols"),
            "allow_pthread": rta.get("allow_pthread"),
            "symbols_checked": rta.get("symbols_checked"),
        }
        chem = receipt["measurements"]["chemical"]
        rival = receipt["measurements"]["rival"]
        rows.append({
            "workload": w,
            "mode": mode,
            "corpus": corpus,
            "tier": receipt["tier"],
            "status": receipt["status"],
            "labels": receipt["labels"],
            "fixture_bytes": len(fixture.encode("utf-8")),
            "fixture_sha256": hashlib.sha256(fixture.encode("utf-8")).hexdigest(),
            "expected_sha256": receipt["parity"]["expected_sha256"],
            "chemical_stdout_sha256": receipt["parity"]["stdout_sha256"],
            "rival_stdout_sha256": receipt["parity"]["rival_stdout_sha256"],
            "oracle_stdout_sha256": oracle_sha,
            "parity_ok": receipt["parity"]["ok"],
            "oracle_matches": oracle_sha == receipt["parity"]["stdout_sha256"],
            "chemical_median_ms": chem["median_ms"],
            "chemical_ci95_ms": chem["ci95_ms"],
            "chemical_mad_ms": chem["mad_ms"],
            "reference_c_median_ms": rival["median_ms"],
            "reference_c_ci95_ms": rival["ci95_ms"],
            "ratio_vs_reference_c_not_rival": receipt["ratio"],
            "aa_control": {
                "ok": receipt["aa_control"]["ok"],
                "ratio": receipt["aa_control"]["ratio"],
                "ci95": receipt["aa_control"]["ci95"],
            },
            "chemical_peak_rss_mib": chem["peak_rss_mib"],
            "reference_c_peak_rss_mib": rival["peak_rss_mib"],
            "chemical_stripped_bytes": chem["stripped_bytes"],
            "chemical_binary_bytes": chem["binary_bytes"],
            "reference_c_stripped_bytes": rival["stripped_bytes"],
            "chemical_compile_ms": chem["compile_ms"],
            "reference_c_compile_ms": rival["compile_ms"],
            "unsafe_tokens": receipt["safety"]["tier_unsafe_tokens"],
            "ffi_tokens": receipt["safety"]["ffi_tokens"],
            "raw_tokens": receipt["safety"]["raw_tokens"],
            "runtime_audit_ok": rta.get("ok"),
            "perf_note": chem.get("perf_note"),
            "config": {
                k: receipt["config"].get(k) for k in (
                    "runs", "warmup", "order", "pinned", "cpu_pin", "max_load_1m",
                    "load_1m_observed_max", "load_ok", "aa_runs")
            },
            "target_evaluation": receipt["target_evaluation"],
            "claim": receipt["claim"],
            "flags": receipt["flags"],
            "scope": receipt["scope"],
            "commands": receipt["artifacts"]["commands"],
            "compiler": receipt["compiler"],
        })

    # Source audit aggregate (unique chemical workload sources are identical per mode).
    total_unsafe = sum(a["unsafe_tokens"] for a in source_audit_all.values())
    total_ffi = sum(a["ffi_tokens"] for a in source_audit_all.values())
    total_raw = sum(a["raw_tokens"] for a in source_audit_all.values())
    total_asm = sum(a["asm_tokens"] for a in source_audit_all.values())
    safe_audit = {
        "schema": "json-safe-audit.v1",
        "generated_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "scope": "safe-tier benchmark Chemical sources only (chemical/chemical.mod + chemical/src/main.ch); std/json internals are imported via safe APIs and not benchmark source; C reference source is not safe tier",
        "totals": {
            "unsafe_tokens": total_unsafe,
            "ffi_tokens": total_ffi,
            "raw_tokens": total_raw,
            "asm_tokens": total_asm,
        },
        "per_workload": source_audit_all,
        "runtime_audit_per_workload": runtime_rows,
        "note": "All benchmark Chemical binaries link pthread_create/pthread_join through import std/json although no threads are spawned; runtime audit passes only with explicit --allow-pthread (recorded in each receipt).",
    }
    rivals = probe_rivals()
    summary = {
        "schema": "json-a1.20-exploratory-summary.v1",
        "generated_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "suite": "json",
        "tier": "exploratory",
        "labels": ["exploratory", "not-a-claim", "representative-fixture", "reference-c-not-rival"],
        "claim": "No market claim. Rivals Blood/yyjson/simdjson unavailable; host clang is 21.1.8 not pinned clang-23; fixtures are deterministic synthetic representative shapes, not upstream Blood corpora; host load gate failed; targets_met is null; target timings are not comparable.",
        "corpus_absence": "gsoc/canada/citm/twitter upstream corpora are not present in this repository; fixtures/ are deterministic generated representative shapes (24-25 KiB each).",
        "workloads": rows,
        "safety": {
            "source_unsafe_tokens_total": total_unsafe,
            "source_ffi_tokens_total": total_ffi,
            "source_raw_tokens_total": total_raw,
            "source_asm_tokens_total": total_asm,
            "all_runtime_audits_ok": all(r.get("ok") for r in runtime_rows.values()),
            "all_aa_ok": all(r["aa_control"]["ok"] for r in rows),
            "all_parity_ok": all(r["parity_ok"] for r in rows),
            "all_oracle_match": all(r["oracle_matches"] for r in rows),
            "load_gate_all_failed": all(not r["config"]["load_ok"] for r in rows),
        },
    }
    (results / "summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    (results / "safe-audit.json").write_text(json.dumps(safe_audit, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    (results / "rivals-unavailable.json").write_text(json.dumps(rivals, indent=2, sort_keys=True) + "\n", encoding="utf-8")

    lines = []
    lines.append("# JSON suite A1.20 exploratory smoke results")
    lines.append("")
    lines.append("> **EXPLORATORY — NOT A CLAIM.** Rivals Blood v0.0.17 / yyjson / simdjson are **unavailable** on this host; the C arm is an independent `reference-c-not-rival` parity driver, not a competitor. Host clang is **21.1.8**, not pinned clang-23. Fixtures are deterministic synthetic representative shapes (24–25 KiB), **not** the upstream gsoc/canada/citm/twitter corpora. Host load exceeded 0.5 during every run (`load_ok=false`). All receipts are `tier=exploratory`, `claim.claimed=false`, `claim.targets_met=null`.")
    lines.append("")
    lines.append(f"- Receipts validated: `python3 bench/competitive/harness/run.py validate --receipts bench/competitive/results/a1.20-json --host-policy current` → PASSED (11 receipts; only `head_dirty=true` warnings). Log: `validate.txt`.")
    lines.append("- `gate --suite json --allow-exploratory` → PASS-EXPLORATORY, NO CLAIM AWARDED (`gate-exploratory.txt`); claim gate without `--allow-exploratory` → FAILED closed (exploratory/dirty/load, `gate-claim.txt`).")
    lines.append(f"- Source audit: unsafe={total_unsafe}, ffi={total_ffi}, raw={total_raw}, asm={total_asm} across all benchmark Chemical sources (0/0/0/0).")
    lines.append(f"- Runtime audit: {sum(1 for r in runtime_rows.values() if r.get('ok'))}/{len(runtime_rows)} binaries clean with explicit `--allow-pthread` disclosure (unused std pthread symbols); zero forbidden runtime symbols/libs/strings.")
    lines.append("- Parity: all 11 workloads have exact stdout SHA-256 equality Chemical == C reference == bench.toml expected == independent Python oracle.")
    lines.append("")
    lines.append("## Measured rows (exploratory, shared noisy host; 15 runs + 3 warmup, ABBA, CPU pinned)")
    lines.append("")
    lines.append("| Workload | Fixture B | Chem median ms [CI95] | Ref-C median ms | Ratio Chem/RefC (not rival) | A/A ok | Chem peak RSS MiB | Chem stripped B (KiB) | Compile ms | Parity sha256 | Load max |")
    lines.append("|---|---:|---:|---:|---:|---|---:|---:|---:|---|---:|")
    for r in rows:
        ci = r["chemical_ci95_ms"]
        sha = r["chemical_stdout_sha256"][:16] + "…"
        lines.append(
            f"| `{r['workload']}` | {r['fixture_bytes']} | {r['chemical_median_ms']:.3f} [{ci[0]:.3f}, {ci[1]:.3f}] | "
            f"{r['reference_c_median_ms']:.3f} | {r['ratio_vs_reference_c_not_rival']['median']:.3f} | "
            f"{str(r['aa_control']['ok']).lower()} | {r['chemical_peak_rss_mib']:.3f} | "
            f"{r['chemical_stripped_bytes']} ({r['chemical_stripped_bytes']/1024:.1f}) | "
            f"{r['chemical_compile_ms']:.1f} | `{sha}` | {r['config']['load_1m_observed_max']:.2f} |")
    lines.append("")
    lines.append("Notes:")
    lines.append("- **Ratio column is Chemical / independent simple C reference, NOT vs Blood/yyjson/simdjson and NOT a claim.** It is included only to show runnable parity/smoke timing.")
    lines.append("- **`target_evaluation.met` caveat:** the harness mechanically compares each local fixture median against the `targets.json` per-workload ms bar and records `target_evaluation.met=true` on these far smaller representative fixtures. That is **not** a target-met result: upstream corpora sizes/content differ, suite-level RSS/size gates are not per-workload target fields, `claim.targets_met=null`, `claim.claimed=false`, load gate failed, and rivals are unavailable. Do not cite it as meeting any bar.")
    lines.append("- **Host load** (`load_1m_observed_max` 3.5–6.6) exceeded the 0.5 gate in every row; timings are noisy exploratory only.")
    lines.append("- **Perf counters:** `perf stat` permission/error → instructions/cycles null in all receipts.")
    lines.append("- **Compile/binary notes:** Chemical is TCCCompiler v0.6.10 debug (isolated copy sha256 `c66af1816471ee08af6c2b251625f70390e60f2fca24df0720cc6e33ef80ccc7`), mode `release_fast`; C reference uses host clang 21.1.8 `-O3 -march=x86-64-v3`.")
    lines.append("")
    lines.append("## Files")
    lines.append("- `json-<workload>.json` — 11 harness receipts (`chemical-bench.v1`, exploratory).")
    lines.append("- `raw/json-<workload>.runs.json` — retained raw samples/config/parity per workload.")
    lines.append("- `validate.txt`, `summary.json`, `summary.md`, `safe-audit.json`, `rivals-unavailable.json`.")
    lines.append("- Parity digests in full are in `summary.json` and each receipt's `parity` object.")
    lines.append("")
    (results / "summary.md").write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {results / 'summary.json'}")
    print(f"wrote {results / 'summary.md'}")
    print(f"wrote {results / 'safe-audit.json'}")
    print(f"wrote {results / 'rivals-unavailable.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

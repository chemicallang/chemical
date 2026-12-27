#!/usr/bin/env python3
"""Combine zlib + lz4 A1.20 exploratory suite results into root artifacts."""
from __future__ import annotations
import json
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]  # .../chemical


def load(p: Path):
    return json.loads(p.read_text())


def demote(md: str) -> str:
    return "\n".join(("##" + line if line.startswith("#") else line) for line in md.splitlines())


def main() -> int:
    zr = load(HERE / "zlib" / "results.json")
    lr = load(HERE / "lz4" / "results.json")
    zraw = load(HERE / "zlib" / "raw_runs.json")
    lraw = load(HERE / "lz4" / "raw_runs.json")
    zrp = load(HERE / "zlib" / "rival_probes.json")
    lrp = load(HERE / "lz4" / "rival_probes.json")
    zfm = load(HERE / "zlib" / "fixture_manifest.json")
    lfm = load(HERE / "lz4" / "fixture_manifest.json")
    combined = {
        "schema": "chemical-a1.20-compression.v1",
        "task": "A1.20 compression track (zlib + lz4)",
        "tier": "exploratory",
        "workload_tier": "idiomatic-safe",
        "status": "exploratory",
        "claim": False,
        "labels": ["exploratory", "not-a-claim", "a1.20", "synthetic-silesia-like-fixture", "rivals-unavailable"],
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": zr["commit"],
        "compiler": zr["compiler"],
        "environment": {"zlib": zr["environment"], "lz4": lr["environment"]},
        "fixture": {"zlib": zfm, "lz4": lfm,
                    "common_note": "Both suites use the same deterministic 524,288-byte synthetic 12-segment Silesia-like fixture; real Silesia-12 corpus absent; not comparable to full-corpus target ms bars."},
        "suite_status": {
            w: {name: {"status": r["status"], "rival_status": r["rival_status"],
                       "median_ms": r["measurements"]["median_ms"],
                       "peak_rss_mib": r["measurements"]["peak_rss_mib"],
                       "stripped_kib": r["measurements"]["stripped_kib"],
                       "parity_ok": r["parity"]["ok"],
                       "targets_met": r["targets"]["targets_met"]}
                for name, r in suite["workloads"].items()}
            for w, suite in (("zlib", zr), ("lz4", lr))
        },
        "rivals": {"zlib": zrp, "lz4": lrp},
        "harness_validation": {
            "attempted": False,
            "reason": ("Custom exploratory results schema used because pinned rivals are unavailable; harness run "
                       "would emit unavailable-only status receipts with no Chemical measurements. Raw commands, "
                       "samples, parity, audits and unavailable rows are recorded here; no claim is made."),
        },
        "suites": {"zlib": zr, "lz4": lr},
        "limitations": [
            "All rows are exploratory/not-a-claim; targets.json bars are goals, not measured results.",
            "Silesia-12 corpus absent; deterministic synthetic 512 KiB fixture used and not comparable to Silesia-12 target ms bars.",
            "Pinned rivals Blood v0.0.17, libdeflate x86-64-v3, liblz4 1.10.0 dev package unavailable on host; recorded with probes/minimum install commands; never zero/fabricated.",
            "zlib compressor emits standard gzip RFC 1952 / fixed-Huffman DEFLATE RFC 1951 with benchmark-defined levels 1/6/9 (not zlib byte-identical sizes); decompression uses safe std compression::gunzip over standard Python gzip fixture.",
            "lz4 codec emits/accepts standard LZ4 raw block and frame v1.6.x formats validated by pure-Python oracle and host liblz4 1.10.0 runtime format decode only (not rival timing); greedy matcher level recorded.",
            "Safe-tier Chemical sources have 0 unsafe/FFI/raw/asm tokens; runtime audit clean with --allow-pthread disclosure of unused std/fs/environment pthread_create/join symbols; single-threaded.",
            "Shared host load exceeded 0.5 and is not claim-grade; no target claimed met; stripped binary sizes miss targets on this TCC build.",
        ],
        "artifacts": {
            "root_results_json": str(HERE / "results.json"),
            "root_raw_runs_json": str(HERE / "raw_runs.json"),
            "root_rival_probes_json": str(HERE / "rival_probes.json"),
            "root_fixture_manifest_json": str(HERE / "fixture_manifest.json"),
            "root_summary_md": str(HERE / "summary.md"),
            "zlib_results_json": str(HERE / "zlib" / "results.json"),
            "lz4_results_json": str(HERE / "lz4" / "results.json"),
        },
    }
    (HERE / "results.json").write_text(json.dumps(combined, indent=2, sort_keys=True) + "\n")
    (HERE / "raw_runs.json").write_text(json.dumps({
        "schema": "chemical-a1.20-compression.raw-runs.v1",
        "task": "A1.20 compression track",
        "suites": {"zlib": zraw, "lz4": lraw},
    }, indent=2, sort_keys=True) + "\n")
    (HERE / "rival_probes.json").write_text(json.dumps({
        "schema": "chemical-a1.20-rival-probes.v1",
        "suites": {"zlib": zrp, "lz4": lrp},
    }, indent=2, sort_keys=True) + "\n")
    (HERE / "fixture_manifest.json").write_text(json.dumps({
        "schema": "chemical-a1.20-fixture-manifest.v1",
        "suites": {"zlib": zfm, "lz4": lfm},
    }, indent=2, sort_keys=True) + "\n")

    zsum = (HERE / "zlib" / "summary.md").read_text()
    lsum = (HERE / "lz4" / "summary.md").read_text()
    head = """# A1.20 compression track (zlib + lz4) results (combined, exploratory)

> **Exploratory only — not a claim-grade receipt and not a market/performance claim.**
> No target bar is claimed met. Pinned rivals (Blood v0.0.17, libdeflate,
> liblz4 1.10.0 dev package) are **unavailable** and carry no fabricated values.
> The real Silesia-12 corpus is absent; both suites use a deterministic 512 KiB
> synthetic 12-segment Silesia-like fixture, so millisecond bars are not comparable.

- Commit: `{head}` (dirty={dirty})
- Compiler: `{comp}` (sha256 `{sha}`; `{ver}`)
- Suite results: `results.json` (this root file embeds both suites under `suites.zlib` / `suites.lz4`);
  detailed per-suite files under `zlib/` and `lz4/`.
- Raw samples/commands: `raw_runs.json`; rival probes: `rival_probes.json`; fixture manifests: `fixture_manifest.json`.
- Harness validation: custom exploratory schema (harness `run` would only emit unavailable-only
  receipts because pinned rivals are unavailable); no claim-grade receipt exists and none is claimed.
- Safe-tier source audit across both suites: 0 `unsafe` / FFI / raw / asm tokens; runtime audits
  clean with explicit `--allow-pthread` disclosure of unused std/fs/environment pthread symbols
  (single-threaded workloads).
- Common limitations: {lims}

""".format(head=zr["commit"]["head"], dirty=zr["commit"]["head_dirty"],
           comp=zr["compiler"]["path"], sha=zr["compiler"]["sha256"], ver=zr["compiler"]["version"],
           lims="; ".join(combined["limitations"]))
    body = head + "\n---\n\n" + demote(zsum) + "\n\n---\n\n" + demote(lsum)
    (HERE / "summary.md").write_text(body)
    print("wrote combined results.json, summary.md, raw_runs.json, rival_probes.json, fixture_manifest.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

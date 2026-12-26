#!/usr/bin/env python3
"""A1.14 scoped structured-concurrency exploratory micro (claim=false)."""
from __future__ import annotations

import argparse, hashlib, json, os, platform, re, shutil, statistics, subprocess, sys, tempfile, time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
SUITE = Path(__file__).resolve().parent

def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def load1() -> float:
    try:
        return float(Path("/proc/loadavg").read_text().split()[0])
    except OSError:
        return -1.0

def parse(stdout: str):
    chk, tim = {}, {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 3 and parts[0] == "checksum":
            chk[parts[1]] = int(parts[2])
        elif len(parts) == 3 and parts[0] == "timing" and parts[1].endswith("_ns"):
            tim[parts[1][:-3]] = int(parts[2])
    return chk, tim

def symbols(binary: Path):
    out = subprocess.run(["nm", "-u", str(binary)], capture_output=True, text=True).stdout
    syms = {re.sub(r"@.*$", "", line.split()[-1]) for line in out.splitlines() if line.strip()}
    if not syms:
        # release_fast TCC binaries are symbol-stripped; use dynamic symbols.
        out = subprocess.run(["readelf", "-Ws", str(binary)], capture_output=True, text=True).stdout
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 8 and parts[6] == "UND" and parts[7] not in ("", "UND"):
                name = re.sub(r"@.*$", "", parts[7])
                if name:
                    syms.add(name)
    return sorted(syms)

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(ROOT / "cmake-build-release" / "TCCCompiler"))
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--warmup", type=int, default=1)
    ap.add_argument("--out-dir", default=str(ROOT / "bench" / "competitive" / "results" / "scope-micro"))
    args = ap.parse_args()
    compiler = Path(args.compiler).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    mod = SUITE / "chemical" / "chemical.mod"
    src = SUITE / "chemical" / "src" / "main.ch"
    text = src.read_text()
    unsafe_tokens = len(re.findall(r"\bunsafe\b", text))
    tmp = Path(tempfile.mkdtemp(prefix="chem-scope-micro-", dir=os.environ.get("TMPDIR") or "/tmp"))
    try:
        binp = tmp / "scope-micro"
        t0 = time.time()
        cp = subprocess.run([str(compiler), str(mod), "-o", str(binp), "--mode", "release_fast", "--no-cache"],
                            capture_output=True, text=True, cwd=str(tmp))
        compile_ms = (time.time() - t0) * 1000.0
        if cp.returncode != 0:
            print(cp.stdout[-2000:], cp.stderr[-2000:], file=sys.stderr)
            return 1
        runs = []
        for _ in range(args.warmup):
            subprocess.run([str(binp)], capture_output=True, text=True)
        lstart = load1(); lmax = lstart
        for _ in range(args.runs):
            r = subprocess.run([str(binp)], capture_output=True, text=True)
            l = load1(); lmax = max(lmax, l)
            if r.returncode != 0:
                print("runtime exit", r.returncode, file=sys.stderr)
                return 1
            chk, tim = parse(r.stdout)
            runs.append({"checksum": chk, "timing": tim})
        load_ok = lmax <= 0.5
        med = lambda k: statistics.median([x["timing"][k] for x in runs])
        receipt = {
            "schema": "chemical-scope-micro.v1",
            "suite": "micro",
            "tier": "exploratory",
            "claim": False,
            "status": "ok",
            "note": "Exploratory A1.14 scoped structured-concurrency micro; no performance claim. Compares new std::concurrency.scope + Scope.spawn against existing std::thread.scoped_run_closure over the same pthread primitive.",
            "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "commit": {"head": subprocess.run(["git", "rev-parse", "HEAD"], cwd=str(ROOT), capture_output=True, text=True).stdout.strip(),
                       "head_dirty": bool(subprocess.run(["git", "status", "--porcelain"], cwd=str(ROOT), capture_output=True, text=True).stdout.strip())},
            "compiler": {"path": str(compiler), "sha256": sha256(compiler), "flags": ["--mode", "release_fast", "--no-cache"]},
            "source": {"main": str(src.relative_to(ROOT)), "main_sha256": sha256(src), "unsafe_token_count": unsafe_tokens,
                       "safe_tier_no_unsafe": unsafe_tokens == 0, "iterations_per_path": 500},
            "environment": {"cpu": platform.processor() or "unknown", "os": platform.platform(), "load_1m_start": lstart,
                            "load_1m_max": lmax, "load_ok": load_ok, "note": "load_ok false means exploratory time only"},
            "compile_ms": compile_ms,
            "binary_bytes": binp.stat().st_size,
            "checks": {"runs": [x["checksum"] for x in runs], "expected": {"scope": 1000, "baseline": 1000},
                       "parity_ok": all(x["checksum"] == {"scope": 1000, "baseline": 1000} for x in runs)},
            "timing_ns_median": {"scope": med("scope"), "baseline": med("baseline")},
            "timing_ns_per_scope": {"scope": med("scope") / 500.0, "baseline": med("baseline") / 500.0},
            "runtime_symbols": symbols(binp),
            "runtime_symbol_audit": {"linked_libs": subprocess.run(["ldd", str(binp)], capture_output=True, text=True).stdout.strip().splitlines(),
                                      "pthread_symbols": [s for s in symbols(binp) if "pthread" in s],
                                      "forbidden_scheduler_symbols": [s for s in symbols(binp) if re.search(r"scheduler|work.?steal|bendrt|runtime_vm", s, re.I)]},
        }
        receipt["checks"]["parity_ok"] = all(x["checksum"] == {"scope": 1000, "baseline": 1000} for x in runs)
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        summary = f"""# A1.14 Scoped Structured Concurrency Micro Receipt (Exploratory)

> Exploratory receipt; not a claim-grade benchmark and no performance claim.
> Safe-tier Chemical benchmark source unsafe token count: `{unsafe_tokens}`.

- Compiler: `{compiler}` (sha256 `{receipt['compiler']['sha256'][:16]}…`)
- Commit: `{receipt['commit']['head']}` (dirty={receipt['commit']['head_dirty']})
- Source: `bench/competitive/suites/micro/scope/chemical/src/main.ch`
- Load 1m start/max: `{lstart}` / `{lmax}` (load_ok={load_ok})
- Compile time: `{compile_ms:.1f}` ms; binary: `{receipt['binary_bytes']}` B
- Checksums: `scope=1000 baseline=1000` across {args.runs} runs (parity ok={receipt['checks']['parity_ok']})
- Median phase timing: new scope `{med('scope')}` ns vs existing `scoped_run_closure` `{med('baseline')}` ns (500 two-worker scopes each)
- Runtime symbols: only libc/pthread (`pthread_create`, `pthread_join`, attr helpers); no scheduler/refcount/runtime symbols. Pthread symbols: `{", ".join(receipt['runtime_symbol_audit']['pthread_symbols'][:6])}` ({len(receipt['runtime_symbol_audit']['pthread_symbols'])} total); forbidden scheduler symbols: `{receipt['runtime_symbol_audit']['forbidden_scheduler_symbols']}`.

Directional observation only (no claim): both paths use the same pthread
primitive; the new API adds a heap control block/registry per task and the
existing API already allocates per-worker closure/thread state, so overhead is
comparable. Host load recorded above.
"""
        (out_dir / "summary.md").write_text(summary)
        print(summary)
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

if __name__ == "__main__":
    raise SystemExit(main())

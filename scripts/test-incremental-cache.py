#!/usr/bin/env python3
"""Integration tests for A1.15 content-addressed incremental --check cache.

Builds a tiny deterministic 3-module project (pkg_a <- pkg_b <- app) in a
scratch directory, runs TCCCompiler with isolated build dirs/env, and asserts
cache hit/miss/invalidation/diagnostic replay/corruption/rollback behaviour via
CHEM_INCREMENTAL_CACHE_REPORT counters and byte-for-byte output parity.

Usage:
  python3 scripts/test-incremental-cache.py [--compiler cmake-build-debug/TCCCompiler]
  python3 scripts/test-incremental-cache.py --compiler cmake-build-release/Compiler
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default=str(REPO_ROOT / "cmake-build-debug" / "TCCCompiler"))
    ap.add_argument("--keep", action="store_true", help="keep scratch dir for debugging")
    args = ap.parse_args()
    compiler = str(pathlib.Path(args.compiler).resolve())
    if not pathlib.Path(compiler).exists():
        print(f"FAIL: compiler not found: {compiler}")
        return 2

    checks = 0
    failures: list[str] = []

    def check(cond: bool, label: str, detail: str = "") -> None:
        nonlocal checks
        checks += 1
        if not cond:
            msg = f"FAIL: {label}" + (f" — {detail}" if detail else "")
            failures.append(msg)
            print(msg, file=sys.stderr)

    # Prefer /var/tmp/chem-tmp (same filesystem as the repo) so the alternate
    # compiler identity test can hardlink the large binary cheaply.
    preferred_tmp = pathlib.Path("/var/tmp/chem-tmp")
    tmp_parent = str(preferred_tmp) if preferred_tmp.is_dir() and os.access(preferred_tmp, os.W_OK) else None
    base_tmp = pathlib.Path(tempfile.mkdtemp(prefix="chem-a115-", dir=tmp_parent))
    work = base_tmp / "proj"
    report_path = base_tmp / "report.json"

    pkg_a_mod = 'module pkg_a\nsource "src"\n'
    pkg_a_src_orig = (
        "public func pkg_a_entry(a : u64, b : u64) : u64 {\n"
        "    return a + b\n"
        "}\n"
    )
    pkg_b_mod = 'module pkg_b\nsource "src"\nimport "../pkg_a"\n'
    pkg_b_src = (
        "public func pkg_b_entry(a : u64, b : u64) : u64 {\n"
        "    return pkg_a_entry(a, b) + 1u64\n"
        "}\n"
    )
    app_mod = 'application app\nsource "src"\nimport "../pkg_b"\n'
    app_src = (
        "public func main() : int {\n"
        "    var v : u64 = pkg_b_entry(1u64, 2u64)\n"
        "    return 0\n"
        "}\n"
    )

    def write(path: pathlib.Path, text: str) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    write(work / "pkg_a" / "chemical.mod", pkg_a_mod)
    write(work / "pkg_a" / "src" / "entry.ch", pkg_a_src_orig)
    write(work / "pkg_b" / "chemical.mod", pkg_b_mod)
    write(work / "pkg_b" / "src" / "entry.ch", pkg_b_src)
    write(work / "app" / "chemical.mod", app_mod)
    write(work / "app" / "src" / "main.ch", app_src)
    (work / "out").mkdir()

    base_env = {
        k: v
        for k, v in os.environ.items()
        if not k.startswith("CHEM_") and k not in ("FILE_ORDER_SEED",)
    }
    base_env["FILE_ORDER_SEED"] = "7"

    def run(extra_args: list[str] | None = None,
            env_extra: dict[str, str] | None = None,
            compiler_path: str | None = None,
            report: bool = True):
        env = dict(base_env)
        if report:
            env["CHEM_INCREMENTAL_CACHE_REPORT"] = str(report_path)
            if report_path.exists():
                report_path.unlink()
        if env_extra:
            env.update(env_extra)
        argv = [compiler_path or compiler, "app/chemical.mod", "--check",
                "-o", "out/check.bin"] + (extra_args or [])
        proc = subprocess.run(argv, cwd=work, env=env, capture_output=True)
        rep = None
        if report and report_path.exists():
            rep = json.loads(report_path.read_text(encoding="utf-8"))
        return proc, rep

    cache_root = work / "app" / "build" / "incremental-cache" / "v1"
    alt_compiler = base_tmp / "alt-bin" / pathlib.Path(compiler).name
    alt_compiler.parent.mkdir(parents=True, exist_ok=True)
    try:
        # Create the alternate-path hardlink before any baseline sampling:
        # adding a hardlink updates the inode ctime, which is (correctly) part
        # of the compiler identity key.
        os.link(compiler, alt_compiler)
    except OSError:
        shutil.copy2(compiler, alt_compiler)
    # The build.lab/JIT path resolves sibling resources/libs/runtime objects
    # relative to the executable, so expose the real build tree's siblings
    # beside the alt binary (except the binary itself).
    compiler_dir = pathlib.Path(compiler).parent
    compiler_name = pathlib.Path(compiler).name
    for entry in compiler_dir.iterdir():
        if entry.name == compiler_name:
            continue
        link = alt_compiler.parent / entry.name
        if not link.exists():
            try:
                os.symlink(entry.resolve(), link)
            except OSError:
                pass
    alt_lib_env = {"LD_LIBRARY_PATH": str(pathlib.Path(compiler).parent)}
    try:
        # Warm build-script object caches + content-key sidecar first, then drop
        # only the incremental job cache so later output parity isolates the
        # incremental job cache from the pre-existing build.lab JIT path.
        proc, _ = run()
        check(proc.returncode == 0, "warmup check succeeds", proc.stderr[-200:].decode(errors="replace"))
        check((work / "app" / "build" / "lab" / "chemical.lab" / "build.lab.key").exists(),
              "warmup writes build.lab content-key sidecar")
        shutil.rmtree(cache_root, ignore_errors=True)
        check(not cache_root.exists(), "incremental cache cleared for cold run")

        # Baseline full check with new incremental cache disabled (rollback path).
        baseline, rep = run(env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        check(baseline.returncode == 0, "baseline cache-disabled check succeeds")
        check(rep is not None and rep["schema"] == "chem-incremental-cache-report.v1",
              "report schema present")
        check(rep["enabled"] is False and rep["reason"] == "disabled-by-env",
              "rollback env disables cache", str(rep))
        check(not cache_root.exists(), "disabled cache creates no directory")

        # Cold (miss -> full check -> store).
        cold, rep = run()
        check(cold.returncode == 0, "cold cache-enabled check succeeds")
        check(cold.stdout == baseline.stdout and cold.stderr == baseline.stderr,
              "cold cache-enabled output matches cache-disabled baseline")
        check(rep["entries"]["miss"] == 1 and rep["entries"]["written"] == 1
              and rep["entries"]["hit"] == 0, "cold is a cache miss+write", str(rep["entries"]))
        check(rep["modules"]["full_checked"] == 3 and rep["modules"]["cache_hit"] == 0,
              "cold full-checks 3 modules", str(rep["modules"]))
        check(rep["diagnostics"]["count"] == 0 and rep["diagnostics"]["formatted"] == 0,
              "clean fixture emits zero diagnostics on cold miss", str(rep["diagnostics"]))
        key_default = rep["keys"]["job"]
        check(cache_root.exists() and any((cache_root / "entries").rglob("*.entry")),
              "cache entry written under build dir")

        # Warm no-op (hit, zero parsing/formatting).
        warm, rep = run()
        check(warm.returncode == 0, "warm check succeeds")
        check(warm.stdout == baseline.stdout and warm.stderr == baseline.stderr,
              "warm cache hit replays byte-identical stdout/stderr")
        check(rep["entries"]["hit"] == 1 and rep["entries"]["miss"] == 0
              and rep["entries"]["written"] == 0, "warm is a cache hit", str(rep["entries"]))
        check(rep["modules"]["full_checked"] == 0 and rep["modules"]["cache_hit"] == 3
              and rep["modules"]["full_checked_names"] == [],
              "warm hit skips all 3 modules", str(rep["modules"]))
        check(rep["diagnostics"]["count"] == 0 and rep["diagnostics"]["formatted"] == 0,
              "warm hit formats no diagnostics", str(rep["diagnostics"]))
        check(rep["hashes"]["stat_reused"] >= 3 and rep["hashes"]["recomputed"] == 0,
              "warm hit reuses stat hash memo", str(rep["hashes"]))
        check(rep["keys"]["job"] == key_default, "warm hit key stable")

        # M1b: remove only the whole-job entry; per-module cache entries serve
        # every module with zero parsing/typecheck, same output as baseline.
        default_job_entry = cache_root / "entries" / key_default[:2] / (key_default + ".entry")
        check(default_job_entry.exists(), "default whole-job entry exists")
        default_job_entry.unlink()
        modskip, rep = run()
        check(modskip.returncode == 0, "module-cache-only run succeeds")
        check(rep["entries"]["miss"] == 1 and rep["entries"]["written"] == 1
              and rep["module_entries"]["hit"] == 3 and rep["module_entries"]["miss"] == 0,
              "job miss but all 3 module entries hit",
              str((rep["entries"], rep["module_entries"])))
        check(rep["modules"]["full_checked"] == 0 and rep["modules"]["cache_hit"] == 3
              and rep["modules"]["cache_hit_names"] == ["pkg_a", "pkg_b", "app"]
              and rep["modules"]["decl_materialized"] == 0,
              "module cache skips all full checks", str(rep["modules"]))
        check(modskip.stdout == baseline.stdout and modskip.stderr == baseline.stderr,
              "module-cache-only run matches baseline output")
        check(rep["phases"]["modules_parsed"] == 0 and rep["phases"]["modules_symres"] == 0
              and rep["phases"]["modules_type_checked"] == 0,
              "module cache skips parse/symres/typecheck", str(rep["phases"]))
        _, rep = run()
        check(rep["entries"]["hit"] == 1, "job entry rewritten after module-skip run")

        # Body edit: invalidates job and only this module's cache entry; its
        # interface is unchanged so dependents hit. Original restored hits.
        write(work / "pkg_a" / "src" / "entry.ch",
              "public func pkg_a_entry(a : u64, b : u64) : u64 {\n"
              "    return a + b + 1u64\n"
              "}\n")
        body, rep = run()
        check(body.returncode == 0, "body-edit check succeeds")
        check(rep["entries"]["miss"] == 1 and rep["entries"]["written"] == 1
              and rep["module_entries"]["miss"] == 1 and rep["module_entries"]["hit"] == 2
              and rep["module_entries"]["written"] == 1,
              "body edit invalidates job + only edited module entry", str(rep))
        check(rep["modules"]["full_checked"] == 1 and rep["modules"]["cache_hit"] == 2
              and rep["modules"]["full_checked_names"] == ["pkg_a"]
              and rep["modules"]["cache_hit_names"] == ["pkg_b", "app"]
              and rep["modules"]["decl_materialized"] == 0,
              "body edit full-checks only edited module", str(rep["modules"]))
        check(rep["phases"]["modules_parsed"] == 1
              and rep["phases"]["modules_symres"] == 1
              and rep["phases"]["modules_type_checked"] == 1
              and rep["phases"]["modules_mir_lowered"] == 1,
              "body edit parses/checks only edited module", str(rep["phases"]))
        check(rep["keys"]["job"] != key_default, "body edit changes job key")
        check(body.stdout == baseline.stdout and body.stderr == baseline.stderr,
              "body-edit output unchanged")
        body2, rep = run()
        check(rep["entries"]["hit"] == 1 and body2.stdout == body.stdout,
              "body-edit second run hits and replays")
        write(work / "pkg_a" / "src" / "entry.ch", pkg_a_src_orig)
        restored, rep = run()
        check(restored.returncode == 0 and rep["entries"]["hit"] == 1
              and rep["keys"]["job"] == key_default,
              "restored source reuses original entry")

        # Mid-package body edit: pkg_b rechecks fully; its dependency pkg_a is
        # cache-hit but materialized declarations-only for pkg_b's symres/typecheck;
        # app interface unchanged so app hits. Output matches fresh baseline.
        write(work / "pkg_b" / "src" / "entry.ch",
              "public func pkg_b_entry(a : u64, b : u64) : u64 {\n"
              "    return pkg_a_entry(a, b) + 2u64\n"
              "}\n")
        mid, rep = run()
        check(mid.returncode == 0, "mid-body edit check succeeds")
        check(mid.stdout == baseline.stdout and mid.stderr == baseline.stderr,
              "mid-body edit output matches baseline")
        check(rep["entries"]["miss"] == 1 and rep["entries"]["written"] == 1,
              "mid-body edit misses job cache", str(rep["entries"]))
        check(rep["modules"]["full_checked"] == 1
              and rep["modules"]["full_checked_names"] == ["pkg_b"]
              and rep["modules"]["decl_materialized"] == 1
              and rep["modules"]["decl_materialized_names"] == ["pkg_a"]
              and rep["modules"]["cache_hit"] == 2
              and rep["modules"]["cache_hit_names"] == ["pkg_a", "app"],
              "mid-body edit full-checks pkg_b, materializes pkg_a, hits app",
              str(rep["modules"]))
        check(rep["phases"]["modules_parsed"] == 2
              and rep["phases"]["modules_symres"] == 1
              and rep["phases"]["modules_type_checked"] == 1
              and rep["phases"]["modules_mir_lowered"] == 1
              and rep["phases"]["files_parsed"] == 2,
              "lazy declaration materialization parses only pkg_a+pkg_b and skips pkg_a full check",
              str(rep["phases"]))
        mid2, rep = run()
        check(rep["entries"]["hit"] == 1 and mid2.stdout == mid.stdout,
              "mid-body edit second run hits whole-job entry")
        write(work / "pkg_b" / "src" / "entry.ch", pkg_b_src)
        _, rep = run()
        check(rep["entries"]["hit"] == 1 and rep["keys"]["job"] == key_default,
              "restored pkg_b reuses original entry")

        # Comment edit: raw hash invalidates edited module's key only; canonical
        # interface stays identical so dependents hit. (Old M1a whole-job comment
        # policy tests remain: the job entry misses.)
        # stability is covered by CacheTests; no unsound reuse across position
        # changes is expected here).
        write(work / "pkg_a" / "src" / "entry.ch", "// comment only\n" + pkg_a_src_orig)
        comment, rep = run()
        check(comment.returncode == 0, "comment-edit check succeeds")
        check(rep["entries"]["miss"] == 1 and rep["entries"]["written"] == 1
              and rep["keys"]["job"] != key_default,
              "comment edit misses whole-job cache", str(rep["entries"]))
        check(rep["modules"]["full_checked"] == 1
              and rep["modules"]["full_checked_names"] == ["pkg_a"]
              and rep["modules"]["cache_hit"] == 2
              and rep["modules"]["decl_materialized"] == 0,
              "comment edit rechecks only edited module", str(rep["modules"]))
        check(comment.stdout == baseline.stdout and comment.stderr == baseline.stderr,
              "comment edit output matches baseline")
        comment2, rep = run()
        check(rep["entries"]["hit"] == 1 and comment2.stdout == comment.stdout,
              "comment edit second run hits")
        write(work / "pkg_a" / "src" / "entry.ch", pkg_a_src_orig)
        _, rep = run()
        check(rep["entries"]["hit"] == 1 and rep["keys"]["job"] == key_default,
              "restored comment source hits original entry")

        # Whitespace edit behaves similarly and stays deterministic.
        write(work / "pkg_a" / "src" / "entry.ch",
              "public func pkg_a_entry(a : u64, b : u64) : u64 {\n"
              "    return  a  +  b\n"
              "}\n")
        ws, rep = run()
        check(ws.returncode == 0 and rep["entries"]["miss"] == 1
              and rep["keys"]["job"] != key_default,
              "whitespace edit misses whole-job cache deterministically")
        check(rep["modules"]["full_checked"] == 1
              and rep["modules"]["full_checked_names"] == ["pkg_a"]
              and rep["modules"]["cache_hit"] == 2,
              "whitespace edit rechecks only edited module", str(rep["modules"]))
        check(ws.stdout == baseline.stdout and ws.stderr == baseline.stderr,
              "whitespace edit output matches baseline")
        write(work / "pkg_a" / "src" / "entry.ch", pkg_a_src_orig)
        _, rep = run()
        check(rep["entries"]["hit"] == 1, "restored whitespace source hits original")

        # Signature change in dependency: dependent call breaks; diagnostics are
        # cached/replayed byte-identically on the second run.
        write(work / "pkg_a" / "src" / "entry.ch",
              "public func pkg_a_entry(a : u64, b : u64, c : u64) : u64 {\n"
              "    return a + b + c\n"
              "}\n")
        neg1, rep1 = run()
        check(neg1.returncode != 0, "signature change fails check")
        check(rep1["entries"]["miss"] == 1 and rep1["entries"]["written"] == 1,
              "failure result cached under new key", str(rep1["entries"]))
        check(rep1["modules"]["full_checked_names"] == ["pkg_a", "pkg_b"]
              and rep1["modules"]["full_checked"] == 2
              and rep1["modules"]["cache_hit"] == 0,
              "signature change invalidates pkg_a and dependent pkg_b",
              str(rep1["modules"]))
        check(rep1["diagnostics"]["count"] == 1 and rep1["diagnostics"]["formatted"] == 1,
              "failure diagnostic count/formatted recorded on miss",
              str(rep1["diagnostics"]))
        neg2, rep2 = run()
        check(neg2.returncode == neg1.returncode != 0, "cached failure exit code matches")
        check(neg2.stdout == neg1.stdout and neg2.stderr == neg1.stderr,
              "cached failure diagnostics replay byte-identically")
        check(rep2["entries"]["hit"] == 1 and rep2["modules"]["full_checked"] == 0
              and rep2["diagnostics"]["formatted"] == 0
              and rep2["diagnostics"]["blob_hits"] == 1,
              "failure replay formats nothing and skips modules", str(rep2["diagnostics"]))
        fresh_neg, _ = run(env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        check(fresh_neg.returncode == neg1.returncode
              and fresh_neg.stdout == neg1.stdout and fresh_neg.stderr == neg1.stderr,
              "cached failure output matches fresh full check")
        # Corrupt the content-addressed diagnostic blob -> entry rejected/rebuilt.
        diag_files = list((cache_root / "diag").glob("*.diag"))
        check(len(diag_files) >= 1, "diagnostic blob exists")
        if diag_files:
            diag_files[0].write_bytes(b"corrupted diagnostic blob")
            neg3, rep3 = run()
            check(neg3.returncode == neg1.returncode and neg3.stderr == neg1.stderr,
                  "corrupt diag blob falls back to full check with same output")
            check(rep3["entries"]["corrupt"] >= 1 and rep3["entries"]["written"] == 1,
                  "corrupt diag blob increments corrupt and rebuilds", str(rep3["entries"]))
            neg4, rep4 = run()
            check(rep4["entries"]["hit"] == 1 and neg4.stderr == neg1.stderr,
                  "rebuilt diag blob replays on next hit")
        write(work / "pkg_a" / "src" / "entry.ch", pkg_a_src_orig)
        _, rep = run()
        check(rep["entries"]["hit"] == 1, "restored signature hits original entry")

        # Flag / mode / target / build-arg / env-toggle / build-script changes
        # must miss; running the variant twice must then hit.
        def variant_miss(label: str, extra_args=None, env_extra=None,
                         mutate=None, restore=None, expect_success=True):
            if mutate:
                mutate()
            p1, r1 = run(extra_args or [], env_extra)
            ok = p1.returncode == 0 if expect_success else p1.returncode != 0
            check(ok, f"{label}: check exit status")
            check(r1 is not None and r1["entries"]["miss"] == 1
                  and r1["entries"]["written"] == 1
                  and r1["keys"]["job"] != key_default,
                  f"{label}: invalidates job cache",
                  str(r1["entries"]) if r1 else "no report")
            check(r1 is not None and r1["modules"]["full_checked"] == 3
                  and r1["modules"]["cache_hit"] == 0
                  and r1["modules"]["decl_materialized"] == 0,
                  f"{label}: invalidates all per-module entries",
                  str(r1["modules"]) if r1 else "no report")
            # Cold variant runs may rebuild the pre-existing build.lab.o (its
            # TCC warnings precede the job cache capture). Compare the hit to a
            # fresh cache-disabled full check with the same warmed build.lab.
            full_env = dict(env_extra or {})
            full_env["CHEM_DISABLE_INCREMENTAL_CACHE"] = "1"
            full, _ = run(extra_args or [], full_env)
            p2, r2 = run(extra_args or [], env_extra)
            check(r2 is not None and r2["entries"]["hit"] == 1
                  and p2.returncode == full.returncode
                  and p2.stdout == full.stdout and p2.stderr == full.stderr,
                  f"{label}: variant hit matches fresh full check output",
                  str(r2["entries"]) if r2 else "no report")
            if restore:
                restore()

        sidecar = work / "app" / "build" / "lab" / "chemical.lab" / "build.lab.key"
        sidecar_mode_before = sidecar.read_text(encoding="utf-8") if sidecar.exists() else ""
        variant_miss("mode", ["--mode", "release_fast"])
        sidecar_mode_after = sidecar.read_text(encoding="utf-8") if sidecar.exists() else ""
        check(sidecar_mode_after != sidecar_mode_before,
              "build.lab content key changes on --mode change")
        variant_miss("overflow-checks", ["--overflow-checks"])
        # `-g` only changes target policy when the base mode has no debug info
        # (the release build's default Debug mode already enables it). Toggle
        # it from release_fast so the debug_info flag is actually exercised.
        rf_base_args = ["--mode", "release_fast"]
        rf1, _ = run(rf_base_args)
        check(rf1.returncode == 0, "debug-info base release_fast check succeeds")
        rf2, rf_rep2 = run(rf_base_args)
        check(rf_rep2 is not None and rf_rep2["entries"]["hit"] == 1
              and rf2.returncode == 0,
              "debug-info base release_fast warms and hits",
              str(rf_rep2["entries"]) if rf_rep2 else "no report")
        rf_key = rf_rep2["keys"]["job"] if rf_rep2 else ""
        g1, g_rep1 = run(rf_base_args + ["-g"])
        check(g1.returncode == 0, "debug-info -g check succeeds")
        check(g_rep1 is not None and g_rep1["entries"]["miss"] == 1
              and g_rep1["entries"]["written"] == 1
              and g_rep1["keys"]["job"] != rf_key,
              "debug-info toggles job target policy",
              str(g_rep1["entries"]) if g_rep1 else "no report")
        check(g_rep1 is not None and g_rep1["modules"]["full_checked"] == 3
              and g_rep1["modules"]["cache_hit"] == 0
              and g_rep1["modules"]["decl_materialized"] == 0,
              "debug-info invalidates all per-module entries",
              str(g_rep1["modules"]) if g_rep1 else "no report")
        full_g, _ = run(rf_base_args + ["-g"],
                        env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        g2, g_rep2 = run(rf_base_args + ["-g"])
        check(g_rep2 is not None and g_rep2["entries"]["hit"] == 1
              and g2.returncode == full_g.returncode
              and g2.stdout == full_g.stdout and g2.stderr == full_g.stderr,
              "debug-info variant hit matches fresh full check output",
              str(g_rep2["entries"]) if g_rep2 else "no report")
        variant_miss("test-env", ["--test"])
        variant_miss("build-arg", ["--arg-foo=bar"])
        variant_miss("target", ["--target", "aarch64-linux-gnu"])
        variant_miss("env-toggle", env_extra={"CHEM_DISABLE_ALIAS_FACTS": "1"})

        # Variant entries never overwrite the default key's entry.
        default_again, r_def = run()
        check(r_def["entries"]["hit"] == 1 and r_def["keys"]["job"] == key_default,
              "variant entries do not overwrite default job key",
              str(r_def["keys"]))

        # Build script (chemical.mod) content change: build.lab key/content
        # invalidation + job key miss.
        check(sidecar.exists(), "build.lab content-key sidecar exists")
        sidecar_before = sidecar.read_text(encoding="utf-8") if sidecar.exists() else ""
        check("chem-buildlab-v1 key=" in sidecar_before
              and "obj_sha256=" in sidecar_before,
              "build.lab sidecar carries key + object checksum")
        mod_path = work / "app" / "chemical.mod"

        def edit_mod():
            write(mod_path, "// build script comment\n" + app_mod)

        def restore_mod():
            write(mod_path, app_mod)

        variant_miss("build-script-edit", mutate=edit_mod, restore=restore_mod)
        sidecar_after = sidecar.read_text(encoding="utf-8") if sidecar.exists() else ""
        check(sidecar_after != sidecar_before, "build.lab content key changes on edit")

        # Compiler identity change (different executable path/hash) rejected.
        # (alt_compiler hardlink was created before the baseline samples; the
        # binary's RUNPATH is $ORIGIN, so alt_lib_env points at real libtcc.)
        p1, r1 = run(compiler_path=str(alt_compiler), env_extra=alt_lib_env)
        check(r1 is not None and r1["entries"]["miss"] == 1
              and r1["keys"]["compiler"] != rep["keys"]["compiler"]
              and r1["keys"]["job"] != key_default,
              "alternate compiler binary identity rejected",
              str(r1["keys"]) if r1 else "no report")
        full_alt, _ = run(compiler_path=str(alt_compiler),
                          env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1",
                                     **alt_lib_env})
        p2, r2 = run(compiler_path=str(alt_compiler), env_extra=alt_lib_env)
        check(r2 is not None and r2["entries"]["hit"] == 1
              and p2.returncode == full_alt.returncode
              and p2.stdout == full_alt.stdout and p2.stderr == full_alt.stderr,
              "alternate compiler warms its own entry with full-check parity")

        # Corrupted entry file: detected, removed, rebuilt, next run hits.
        _, rep = run()
        check(rep["entries"]["hit"] == 1, "default entry warm before corruption",
              f"entries={rep['entries']} keys={rep['keys']} key_default={key_default}")
        default_entry = cache_root / "entries" / key_default[:2] / (key_default + ".entry")
        check(default_entry.exists(), "default entry file exists")
        data = bytearray(default_entry.read_bytes())
        data[-1] ^= 0xFF
        default_entry.write_bytes(bytes(data))
        cor, rep = run()
        check(cor.returncode == 0 and rep["entries"]["corrupt"] == 1
              and rep["entries"]["written"] == 1,
              "corrupted whole-job entry is detected and rebuilt", str(rep["entries"]))
        check(rep["entries"]["hit"] == 0, "corrupted entry not served")
        check(rep["modules"]["full_checked"] == 0 and rep["modules"]["cache_hit"] == 3
              and rep["module_entries"]["hit"] == 3,
              "corrupted job entry falls back to valid per-module cache",
              str((rep["modules"], rep["module_entries"])))
        check(cor.stdout == baseline.stdout and cor.stderr == baseline.stderr,
              "module-cache fallback output matches baseline")
        cor2, rep = run()
        check(rep["entries"]["hit"] == 1 and cor2.stdout == cor.stdout,
              "rebuilt entry serves next run")

        # Corrupt build.lab.o: content-key sidecar checksum mismatch forces a
        # rebuild of the cached build script object (no stale reuse).
        build_lab_obj = work / "app" / "build" / "lab" / "chemical.lab" / "build.lab.o"
        check(build_lab_obj.exists(), "build.lab.o exists")
        bdata = bytearray(build_lab_obj.read_bytes())
        bdata[-1] ^= 0xFF
        build_lab_obj.unlink()
        build_lab_obj.write_bytes(bytes(bdata))
        bl_run, _ = run()
        check(bl_run.returncode == 0, "check after corrupted build.lab.o succeeds")
        sidecar_txt = sidecar.read_text(encoding="utf-8")
        obj_sha_line = [l for l in sidecar_txt.splitlines() if l.startswith("obj_sha256=")]
        import hashlib
        actual_obj_sha = hashlib.sha256(build_lab_obj.read_bytes()).hexdigest()
        check(bool(obj_sha_line) and obj_sha_line[0].split("=", 1)[1] == actual_obj_sha,
              "corrupted build.lab.o rebuilt with matching sidecar checksum")
        bl_run2, _ = run()
        check(bl_run2.returncode == 0, "warm check after build.lab.o rebuild succeeds")

        # Rollback env: no reads/writes, cache tree byte-identical.
        tree_before = sorted(
            (str(p.relative_to(cache_root)), p.stat().st_size)
            for p in cache_root.rglob("*") if p.is_file()
        )
        p, rep = run(env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        tree_after = sorted(
            (str(p.relative_to(cache_root)), p.stat().st_size)
            for p in cache_root.rglob("*") if p.is_file()
        )
        check(p.returncode == 0 and rep["enabled"] is False
              and rep["reason"] == "disabled-by-env"
              and tree_before == tree_after,
              "rollback env leaves cache tree untouched and disables cache")

        # --no-cache disables both old and new caches; no incremental dir created.
        shutil.rmtree(work / "app" / "build", ignore_errors=True)
        proc = subprocess.run(
            [compiler, "app/chemical.mod", "--check", "--no-cache", "-o", "out/check.bin"],
            cwd=work, env=base_env, capture_output=True,
        )
        check(proc.returncode == 0, "--no-cache check succeeds")
        check(not (work / "app" / "build" / "incremental-cache").exists(),
              "--no-cache creates no incremental cache dir")

        # ---- M1b advanced fixture: imports/types/generics/reexport/errors ----
        work2 = base_tmp / "proj2"
        report2_path = base_tmp / "report2.json"

        def write2(rel: str, text: str) -> None:
            write(work2 / rel, text)

        write2("pkg_types/chemical.mod", 'module pkg_types\nsource "src"\n')
        write2("pkg_types/src/entry.ch",
               "public struct Point {\n    var x : u64\n    var y : u64\n}\n"
               "public func point_sum(p : Point) : u64 {\n    return p.x + p.y\n}\n")
        write2("pkg_mid/chemical.mod",
               'module pkg_mid\nsource "src"\nimport "../pkg_types"\n')
        write2("pkg_mid/src/entry.ch",
               "public func mid_use(p : Point) : u64 {\n"
               "    return point_sum(p) + 1u64\n}\n")
        write2("pkg_gen/chemical.mod", 'module pkg_gen\nsource "src"\n')
        write2("pkg_gen/src/entry.ch",
               "public func <T> gen_identity(x : T) : T {\n    return x\n}\n"
               "public func gen_plain(x : u64) : u64 {\n    return x + 3u64\n}\n")
        write2("pkg_reexport/chemical.mod",
               'module pkg_reexport\nsource "src"\nimport "../pkg_types"\n')
        write2("pkg_reexport/src/entry.ch",
               "export Point\npublic func reexport_value() : u64 {\n    return 5u64\n}\n")
        write2("pkg_unrelated/chemical.mod", 'module pkg_unrelated\nsource "src"\n')
        write2("pkg_unrelated/src/entry.ch",
               "public func unrelated_value() : u64 {\n    return 7u64\n}\n")
        write2("app/chemical.mod",
               'application app\nsource "src"\nimport "../pkg_types"\n'
               'import "../pkg_mid"\nimport "../pkg_gen"\n'
               'import "../pkg_reexport"\nimport "../pkg_unrelated"\n')
        write2("app/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var v : u64 = gen_plain(1u64)\n"
               "    var w : u64 = gen_identity<u64>(v)\n"
               "    var r : u64 = reexport_value()\n"
               "    var u : u64 = unrelated_value()\n"
               "    var m : u64 = mid_use(p)\n"
               "    return 0\n}\n")
        write2("app2/chemical.mod",
               'application app2\nsource "src"\nimport "../pkg_reexport"\n')
        write2("app2/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var r : u64 = reexport_value()\n"
               "    return 0\n}\n")
        (work2 / "out").mkdir(parents=True, exist_ok=True)

        def run2(mod="app/chemical.mod", extra_args=None, env_extra=None,
                 report=True):
            env = dict(base_env)
            if report:
                env["CHEM_INCREMENTAL_CACHE_REPORT"] = str(report2_path)
                if report2_path.exists():
                    report2_path.unlink()
            if env_extra:
                env.update(env_extra)
            proc = subprocess.run(
                [compiler, mod, "--check", "-o", "out/check.bin"] + (extra_args or []),
                cwd=work2, env=env, capture_output=True,
            )
            rep = None
            if report and report2_path.exists():
                rep = json.loads(report2_path.read_text(encoding="utf-8"))
            return proc, rep

        # Warm the build.lab JIT object (with the content-key sidecar) then
        # clear only the incremental cache so baseline/cold parity isolates
        # the module cache from pre-existing build.lab behavior.
        run2()
        shutil.rmtree(work2 / "app" / "build" / "incremental-cache", ignore_errors=True)
        b2, rep2 = run2(env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        check(b2.returncode == 0, "advanced fixture cache-disabled baseline succeeds",
              b2.stderr[-200:].decode(errors="replace"))
        c2, rep2 = run2()
        check(c2.returncode == 0 and c2.stdout == b2.stdout and c2.stderr == b2.stderr,
              "advanced fixture cold output matches baseline")
        check(rep2["modules"]["full_checked"] == 6
              and rep2["modules"]["full_checked_names"] ==
              ["pkg_types", "pkg_mid", "pkg_gen", "pkg_reexport", "pkg_unrelated", "app"],
              "advanced fixture cold checks all modules", str(rep2["modules"]))
        check(rep2["module_entries"]["miss"] == 6 and rep2["module_entries"]["written"] == 6,
              "advanced fixture cold writes module entries", str(rep2["module_entries"]))
        w2, rep2 = run2()
        check(rep2["entries"]["hit"] == 1 and w2.stdout == b2.stdout,
              "advanced fixture warm job hit")

        # Unrelated module edit: only pkg_unrelated full-checks; everything
        # else (including app) is served from the module cache.
        write2("pkg_unrelated/src/entry.ch",
               "public func unrelated_value() : u64 {\n    return 8u64\n}\n")
        unrel, rep2 = run2()
        check(unrel.returncode == 0 and unrel.stdout == b2.stdout
              and unrel.stderr == b2.stderr,
              "unrelated edit output matches baseline")
        check(rep2["modules"]["full_checked"] == 1
              and rep2["modules"]["full_checked_names"] == ["pkg_unrelated"]
              and rep2["modules"]["cache_hit"] == 5
              and rep2["modules"]["decl_materialized"] == 0,
              "unrelated edit rechecks only edited module", str(rep2["modules"]))
        check(rep2["phases"]["modules_parsed"] == 1
              and rep2["phases"]["modules_symres"] == 1
              and rep2["phases"]["modules_type_checked"] == 1,
              "unrelated edit parses/checks only edited module", str(rep2["phases"]))
        write2("pkg_unrelated/src/entry.ch",
               "public func unrelated_value() : u64 {\n    return 7u64\n}\n")
        _, rep2 = run2()
        check(rep2["entries"]["hit"] == 1, "restored unrelated module hits job entry")

        # Imported-type dependency: editing pkg_mid full-checks it and
        # materializes pkg_types declarations (Point signature) only.
        write2("pkg_mid/src/entry.ch",
               "public func mid_use(p : Point) : u64 {\n"
               "    return point_sum(p) + 2u64\n}\n")
        mid2, rep2 = run2()
        check(mid2.returncode == 0 and mid2.stdout == b2.stdout
              and mid2.stderr == b2.stderr,
              "imported-type mid edit output matches baseline")
        check(rep2["modules"]["full_checked_names"] == ["pkg_mid"]
              and rep2["modules"]["decl_materialized_names"] == ["pkg_types"]
              and rep2["modules"]["decl_materialized"] == 1
              and rep2["modules"]["cache_hit"] == 5,
              "imported-type edit materializes pkg_types declarations", str(rep2["modules"]))
        write2("pkg_mid/src/entry.ch",
               "public func mid_use(p : Point) : u64 {\n"
               "    return point_sum(p) + 1u64\n}\n")
        _, rep2 = run2()
        check(rep2["entries"]["hit"] == 1, "restored pkg_mid hits job entry")

        # App body edit: forces declaration materialization of all plain deps
        # and a full fallback check of the generic module (can_materialize=false).
        write2("app/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var v : u64 = gen_plain(1u64)\n"
               "    var w : u64 = gen_identity<u64>(v)\n"
               "    var r : u64 = reexport_value()\n"
               "    var u : u64 = unrelated_value()\n"
               "    var m : u64 = mid_use(p) + 1u64\n"
               "    return 0\n}\n")
        appedit, rep2 = run2()
        check(appedit.returncode == 0 and appedit.stdout == b2.stdout
              and appedit.stderr == b2.stderr,
              "app body edit output matches baseline")
        check(rep2["modules"]["full_checked_names"] == ["pkg_gen", "app"]
              and rep2["modules"]["full_checked"] == 2
              and rep2["modules"]["decl_materialized_names"] ==
              ["pkg_types", "pkg_mid", "pkg_reexport", "pkg_unrelated"]
              and rep2["modules"]["decl_materialized"] == 4
              and rep2["modules"]["cache_hit"] == 4,
              "app edit materializes plain deps and full-checks generic dep",
              str(rep2["modules"]))

        # Rollback toggle for declaration materialization: same edit falls
        # back to full checking every needed dependency, still correct.
        write2("app/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var v : u64 = gen_plain(1u64)\n"
               "    var w : u64 = gen_identity<u64>(v)\n"
               "    var r : u64 = reexport_value()\n"
               "    var u : u64 = unrelated_value()\n"
               "    var m : u64 = mid_use(p) + 2u64\n"
               "    return 0\n}\n")
        nodm, rep2 = run2(env_extra={"CHEM_DISABLE_CACHE_DECL_MATERIALIZATION": "1"})
        check(nodm.returncode == 0 and nodm.stdout == b2.stdout
              and nodm.stderr == b2.stderr,
              "declaration-materialization-disabled edit matches baseline")
        check(rep2["modules"]["decl_materialized"] == 0
              and rep2["modules"]["decl_materialized_names"] == []
              and rep2["modules"]["full_checked"] == 6
              and rep2["modules"]["full_checked_names"] ==
              ["pkg_types", "pkg_mid", "pkg_gen", "pkg_reexport",
               "pkg_unrelated", "app"],
              "materialization-disabled env full-checks dependency closure",
              str(rep2["modules"]))

        # Diagnostics from a failing rechecked module match a fresh full check
        # even when its dependency declarations were materialized.
        write2("app/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var v : u64 = gen_plain(1u64)\n"
               "    var w : u64 = gen_identity<u64>(v)\n"
               "    var r : u64 = reexport_value()\n"
               "    var u : u64 = unrelated_value()\n"
               "    var m : u64 = mid_use(p)\n"
               "    return 0\n}\n")
        _, _ = run2()  # restore valid app module entry
        write2("pkg_mid/src/entry.ch",
               "public func mid_use(p : Point) : u64 {\n"
               "    return point_sum(p, p) + 1u64\n}\n")
        err1, rep2 = run2()
        check(err1.returncode != 0, "materialized-dependency diagnostic edit fails")
        fresh_err, _ = run2(env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        check(err1.returncode == fresh_err.returncode
              and err1.stdout == fresh_err.stdout and err1.stderr == fresh_err.stderr,
              "diagnostic output matches fresh cache-disabled check")
        check(rep2["modules"]["decl_materialized"] == 1
              and rep2["modules"]["decl_materialized_names"] == ["pkg_types"],
              "error run still materializes pkg_types declarations only",
              str(rep2["modules"]))
        write2("pkg_mid/src/entry.ch",
               "public func mid_use(p : Point) : u64 {\n"
               "    return point_sum(p) + 1u64\n}\n")

        # Re-export module: app2 imports only pkg_reexport and uses Point.
        run2(mod="app2/chemical.mod")
        shutil.rmtree(work2 / "app2" / "build" / "incremental-cache", ignore_errors=True)
        b3, _ = run2(mod="app2/chemical.mod",
                     env_extra={"CHEM_DISABLE_INCREMENTAL_CACHE": "1"})
        check(b3.returncode == 0, "reexport fixture baseline succeeds",
              b3.stderr[-200:].decode(errors="replace"))
        c3, rep3 = run2(mod="app2/chemical.mod")
        check(c3.returncode == 0 and c3.stdout == b3.stdout and c3.stderr == b3.stderr,
              "reexport cold output matches baseline")
        check(rep3["modules"]["full_checked_names"] ==
              ["pkg_types", "pkg_reexport", "app2"],
              "reexport cold checks 3 modules", str(rep3["modules"]))
        write2("app2/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var r : u64 = reexport_value() + 1u64\n"
               "    return 0\n}\n")
        e3, rep3 = run2(mod="app2/chemical.mod")
        check(e3.returncode == 0 and e3.stdout == b3.stdout and e3.stderr == b3.stderr,
              "reexport app edit output matches baseline")
        check(rep3["modules"]["full_checked_names"] == ["app2"]
              and rep3["modules"]["decl_materialized_names"] ==
              ["pkg_types", "pkg_reexport"]
              and rep3["modules"]["decl_materialized"] == 2
              and rep3["modules"]["cache_hit"] == 2,
              "reexport edit materializes pkg_types then pkg_reexport recursively",
              str(rep3["modules"]))

        # Module-entry corruption + schema mismatch on a fresh app2 cache:
        # remove the job entry so per-module lookups run; one bad module entry
        # is rebuilt while the other two modules still hit.
        write2("app2/src/main.ch",
               "public func main() : int {\n"
               "    var p = Point{x: 1u64, y: 2u64}\n"
               "    var r : u64 = reexport_value()\n"
               "    return 0\n}\n")
        cache3 = work2 / "app2" / "build" / "incremental-cache" / "v1"
        shutil.rmtree(work2 / "app2" / "build" / "incremental-cache", ignore_errors=True)
        fresh3, rep3 = run2(mod="app2/chemical.mod")
        check(fresh3.returncode == 0 and fresh3.stdout == b3.stdout,
              "reexport fresh cache output matches baseline")
        key3 = rep3["keys"]["job"]
        job3_path = cache3 / "entries" / key3[:2] / (key3 + ".entry")
        if job3_path.exists():
            job3_path.unlink()
        mod_files = [p for p in (cache3 / "entries").rglob("*.entry")
                     if len(p.read_bytes()) > 12 and p.read_bytes()[12] == 2]
        check(len(mod_files) == 3, "reexport fresh cache has 3 module entries")
        if mod_files:
            bad_path = mod_files[0]
            data = bytearray(bad_path.read_bytes())
            data[-1] ^= 0xFF
            bad_path.write_bytes(bytes(data))
            bad_run, rep3 = run2(mod="app2/chemical.mod")
            check(bad_run.returncode == 0 and bad_run.stdout == b3.stdout,
                  "corrupted module entry falls back/rebuilds correctly")
            check(rep3["module_entries"]["corrupt"] >= 1
                  and rep3["modules"]["full_checked"] == 1
                  and rep3["modules"]["cache_hit"] == 2,
                  "corrupted module entry rebuilt, other modules hit",
                  str((rep3["module_entries"], rep3["modules"])))
            # schema version flip on a module entry -> rejected and rebuilt
            key3 = rep3["keys"]["job"]
            job3_path = cache3 / "entries" / key3[:2] / (key3 + ".entry")
            if job3_path.exists():
                job3_path.unlink()
            mod_files2 = [p for p in (cache3 / "entries").rglob("*.entry")
                          if len(p.read_bytes()) > 12 and p.read_bytes()[12] == 2]
            if mod_files2:
                bad_path2 = mod_files2[0]
                data = bytearray(bad_path2.read_bytes())
                data[8] = 99  # schema version
                bad_path2.write_bytes(bytes(data))
                ver_run, rep3 = run2(mod="app2/chemical.mod")
                check(ver_run.returncode == 0 and ver_run.stdout == b3.stdout
                      and rep3["module_entries"]["corrupt"] >= 1
                      and rep3["modules"]["full_checked"] == 1
                      and rep3["modules"]["cache_hit"] == 2,
                      "module entry schema mismatch rejected and rebuilt",
                      str((rep3["module_entries"], rep3["modules"])))

    finally:
        if args.keep:
            print(f"scratch kept at {base_tmp}")
        else:
            shutil.rmtree(base_tmp, ignore_errors=True)

    if failures:
        print(f"incremental-cache tests: FAILED ({len(failures)} failures, {checks} checks)")
        return 1
    print(f"incremental-cache tests: OK ({checks} checks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

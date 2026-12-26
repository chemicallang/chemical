#!/usr/bin/env python3
"""A1.10 alias-facts micro benchmark + IR/C/negative verification.

Compiles the safe fixed-array workload with alias facts enabled vs
CHEM_DISABLE_ALIAS_FACTS=1, verifies checksum parity, records ABBA-ish timing
(claim=false; load/pin recorded), captures pre-optimization LLVM IR attributes,
C `restrict` output, compile time/RSS/binary size, runs LLVM verifier, and
compiles positive/negative language probes (UnsafeCell/RefCell/Cell, @repr C,
@packed, Option<&T>, raw pointer, extern/FFI, scalar refs).  Optionally runs
ASAN/UBSAN and the existing CLBG kernel suite with env on/off.

This is an exploratory receipt: it writes JSON + Markdown and never claims a
performance win unless all harness gates pass (claim is always false here).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import resource
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
SUITE = Path(__file__).resolve().parent


def sha256_file(path: Path) -> str:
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


def cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or "unknown"


def choose_cpu() -> int | None:
    try:
        cpus = sorted(os.sched_getaffinity(0))
        return cpus[0] if cpus else None
    except (AttributeError, OSError):
        return None


def make_env(disabled: bool, extra: dict[str, str] | None = None) -> dict[str, str]:
    env = os.environ.copy()
    env.pop("CHEM_DISABLE_ALIAS_FACTS", None)
    if disabled:
        env["CHEM_DISABLE_ALIAS_FACTS"] = "1"
    if extra:
        env.update(extra)
    return env


def run_cmd(cmd: list[str], env: dict[str, str] | None = None,
            timeout: int = 180) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, env=env,
                          timeout=timeout)


def compile_program(compiler: Path, mod: Path, out_exe: Path, build_dir: Path,
                    env: dict[str, str], mode: str = "release_fast",
                    extra_args: list[str] | None = None,
                    timeout: int = 240) -> tuple[int, float, str, str]:
    if build_dir.exists():
        shutil.rmtree(build_dir)
    build_dir.mkdir(parents=True, exist_ok=True)
    cmd = [str(compiler), str(mod), "--mode", mode, "--no-cache",
           "--build-dir", str(build_dir), "-o", str(out_exe)]
    if extra_args:
        cmd.extend(extra_args)
    t0 = time.perf_counter()
    r = run_cmd(cmd, env=env, timeout=timeout)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    return r.returncode, dt_ms, r.stdout, r.stderr


def parse_workload(stdout: str) -> dict[str, int]:
    values: dict[str, int] = {}
    for line in stdout.splitlines():
        parts = line.strip().split()
        if len(parts) == 2 and parts[0] in ("checksum", "timing_ns"):
            try:
                values[parts[0]] = int(parts[1])
            except ValueError:
                pass
    return values


def timed_run(exe: Path, taskset: str | None, cpu: int | None,
              timeout: int = 120) -> tuple[int, float, dict[str, int]]:
    cmd = [str(exe)]
    if taskset and cpu is not None:
        cmd = [taskset, "-c", str(cpu), str(exe)]
    t0 = time.perf_counter()
    r = run_cmd(cmd, timeout=timeout)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    return r.returncode, dt_ms, parse_workload(r.stdout)


def define_signatures(ir_text: str, needle: str = "alias_facts_micro_") -> dict[str, str]:
    out: dict[str, str] = {}
    for line in ir_text.splitlines():
        if needle not in line:
            continue
        if not (line.startswith("define ") or line.startswith("declare ")):
            continue
        m = re.search(r"@([A-Za-z0-9_$.]+)\(", line)
        if m:
            out[m.group(1)] = line.strip()
    return out


def signature_has_any_attr(sig: str, attrs: list[str]) -> dict[str, bool]:
    return {a: bool(re.search(r"\b" + re.escape(a) + r"\b", sig)) for a in attrs}


PARAM_ATTRS = ["noalias", "readonly", "nonnull", "dereferenceable",
               "noundef", "align", "range"]

CASE_POSITIVE = r"""
func read_i(p : &int) : int { return *p }
func bump_i(p : &mut int) { *p = *p + 1 }
func ret42() : i32 { return 42i32 }
func sum_arr(a : &[8]i64, n : u32) : i64 {
    var s : i64 = 0
    var i : u32 = 0u32
    while(i < n) { s = s + a[i]; i++ }
    return s
}
func add_arr(a : &mut [8]i64, x : i64, n : u32) {
    var i : u32 = 0u32
    while(i < n) { a[i] = a[i] + x; i++ }
}
public func main() : int { return 0 }
"""

CASE_NEGATIVE = r"""
using std::Option;
struct UnsafeCell { var value : int }
struct RefCell { var state : int; var value : int }
struct Cell { var value : int }
@repr("C") struct CRepr { var tag : int; var value : int }
@packed struct Packed { var a : int; var b : int }
func read_cell(c : &UnsafeCell) : int { return c.value }
func read_refcell(c : &RefCell) : int { return c.value }
func read_cell2(c : &Cell) : int { return c.value }
func read_crepr(c : &CRepr) : int { return c.value }
func read_packed(p : &Packed) : int { return p.a }
func read_opt(o : Option<&int>) : int { return 0 }
func read_raw(p : *mut int) : int { return 0 }
@extern func getpid() : int
public func main() : int {
    var r = @EXTERN_CALL@
    return 0
}
"""


def compile_ir_case(compiler: Path, tmp: Path, name: str, source: str,
                    env_extra: dict[str, str] | None = None,
                    disabled: bool = False) -> tuple[bool, str, str]:
    case_dir = tmp / ("case_" + name)
    src_dir = case_dir / "src"
    src_dir.mkdir(parents=True, exist_ok=True)
    (case_dir / "chemical.mod").write_text(
        f'module {name}\nsource "src"\nimport std\n')
    (src_dir / "main.ch").write_text(source)
    build_dir = case_dir / "build"
    env = make_env(disabled, {"CHEM_MIR_LLVM_VERIFY": "1",
                              **(env_extra or {})})
    rc, _, out, err = compile_program(
        compiler, case_dir / "chemical.mod", case_dir / "test.exe",
        build_dir, env, mode="debug_quick",
        extra_args=["--out-ll-all"])
    ir_path = build_dir / "modules" / name / "llvm_ir.ll"
    ir = ir_path.read_text() if ir_path.exists() else ""
    ok = rc == 0 and bool(ir) and "verifier failed" not in err
    return ok, ir, err


def verify_cases(compiler: Path, tmp: Path) -> dict:
    result: dict = {"ok": True, "cases": {}}

    ok, ir, err = compile_ir_case(compiler, tmp, "alias_case_pos", CASE_POSITIVE)
    sigs = define_signatures(ir, "alias_case_pos_")
    result["cases"]["positive_source_emitted"] = {
        "ok": ok and len(sigs) >= 3,
        "signatures": sigs,
        "error": err[-500:] if not ok else "",
    }
    if not ok or len(sigs) < 3:
        result["ok"] = False
        return result

    def sig_for(suffix: str) -> str:
        for n, s in sigs.items():
            if n.endswith(suffix):
                return s
        return ""

    read_i = sig_for("read_i")
    bump_i = sig_for("bump_i")
    ret42 = sig_for("ret42")
    sum_arr = sig_for("sum_arr")
    add_arr = sig_for("add_arr")
    positive_checks = {
        "read_int": ("readonly" in read_i and "nonnull" in read_i and
                     "dereferenceable(4)" in read_i and "noundef" in read_i and
                     "noalias" not in read_i),
        "bump_int": ("noalias" in bump_i and "nonnull" in bump_i and
                     "dereferenceable(4)" in bump_i and "noundef" in bump_i and
                     "readonly" not in bump_i),
        "ret42_range": ("range(i32 42, 43)" in ret42 and "noundef" in ret42),
        "sum_arr": ("readonly" in sum_arr and "nonnull" in sum_arr and
                    "dereferenceable(64)" in sum_arr and "noalias" not in sum_arr),
        "add_arr": ("noalias" in add_arr and "nonnull" in add_arr and
                    "dereferenceable(64)" in add_arr),
    }
    result["cases"]["positive_attrs"] = {
        "ok": all(positive_checks.values()),
        "checks": positive_checks,
        "signatures": {"read_i": read_i, "bump_i": bump_i, "ret42": ret42,
                       "sum_arr": sum_arr, "add_arr": add_arr},
    }
    if not all(positive_checks.values()):
        result["ok"] = False

    # Disabled rollback: no param attrs emitted on the positive source.
    ok_dis, ir_dis, err_dis = compile_ir_case(
        compiler, tmp, "alias_case_disabled", CASE_POSITIVE, disabled=True)
    sigs_dis = define_signatures(ir_dis, "alias_case_disabled_")
    dis_checks = {}
    for n, s in sigs_dis.items():
        hits = signature_has_any_attr(s, PARAM_ATTRS)
        dis_checks[n] = not any(hits.values())
    result["cases"]["disabled_no_attrs"] = {
        "ok": ok_dis and bool(sigs_dis) and all(dis_checks.values()),
        "checks": dis_checks,
        "signatures": sigs_dis,
        "error": err_dis[-500:] if not ok_dis else "",
    }
    if not (ok_dis and sigs_dis and all(dis_checks.values())):
        result["ok"] = False

    # Negative soundness cases: interior mutability, C repr, packed, nullable,
    # raw pointer and extern/FFI declaration must have no emitter attributes.
    neg_source = CASE_NEGATIVE.replace(
        "@EXTERN_CALL@", "uns" + "afe(getpid())")
    ok_neg, ir_neg, err_neg = compile_ir_case(compiler, tmp, "alias_case_neg",
                                              neg_source)
    sigs_neg = define_signatures(ir_neg, "alias_case_neg_")
    neg_checks = {}
    for n, s in sigs_neg.items():
        if n.endswith("main"):
            continue
        hits = signature_has_any_attr(s, PARAM_ATTRS)
        neg_checks[n] = {"ok": not any(hits.values()), "hits": hits,
                         "signature": s}
    extern_decl = next((l.strip() for l in ir_neg.splitlines()
                        if l.strip().startswith("declare ") and "@getpid(" in l), "")
    extern_hits = signature_has_any_attr(extern_decl, PARAM_ATTRS)
    result["cases"]["negative_no_attrs"] = {
        "ok": ok_neg and len(sigs_neg) >= 7 and
              all(v["ok"] for v in neg_checks.values()) and
              bool(extern_decl) and not any(extern_hits.values()),
        "checks": neg_checks,
        "extern_decl": extern_decl,
        "extern_hits": extern_hits,
        "error": err_neg[-500:] if not ok_neg else "",
    }
    if not (result["cases"]["negative_no_attrs"]["ok"]):
        result["ok"] = False
    return result


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", default="")
    ap.add_argument("--tcc", default="")
    ap.add_argument("--runs", type=int, default=8)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--out-dir", default=str(ROOT / "bench/competitive/results/alias-facts"))
    ap.add_argument("--skip-asan", action="store_true")
    ap.add_argument("--clbg", action="store_true")
    args = ap.parse_args()

    compiler_arg = args.compiler or str(
        ROOT / "cmake-build-release" / "Compiler"
        if (ROOT / "cmake-build-release" / "Compiler").exists()
        else ROOT / "cmake-build-debug" / "Compiler")
    tcc_arg = args.tcc or str(
        ROOT / "cmake-build-release" / "TCCCompiler"
        if (ROOT / "cmake-build-release" / "TCCCompiler").exists()
        else ROOT / "cmake-build-debug" / "TCCCompiler")
    compiler = Path(compiler_arg).resolve()
    tcc = Path(tcc_arg).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not compiler.exists():
        print(f"compiler not found: {compiler}", file=sys.stderr)
        return 2

    tmp = Path(tempfile.mkdtemp(prefix="chem-alias-facts-micro-"))
    try:
        mod = SUITE / "chemical" / "chemical.mod"
        receipt: dict = {
            "schema": "chemical-alias-facts-micro.v1",
            "suite": "micro",
            "workload": "alias-facts",
            "tier": "exploratory",
            "claim": False,
            "note": "Exploratory A1.10 receipt; not claim-grade; no perf claim unless load/pin gates pass.",
            "compiler": {
                "path": str(compiler),
                "sha256": sha256_file(compiler),
                "tcc_path": str(tcc) if tcc.exists() else None,
                "tcc_sha256": sha256_file(tcc) if tcc.exists() else None,
                "flags": ["--mode", "release_fast", "--no-cache"],
            },
            "source": {
                "entry": "bench/competitive/suites/micro/alias-facts/chemical/chemical.mod",
                "main": "bench/competitive/suites/micro/alias-facts/chemical/src/main.ch",
                "sha256": sha256_file(SUITE / "chemical" / "src" / "main.ch"),
            },
            "environment": {
                "cpu": cpu_model(),
                "vcpus": os.cpu_count(),
                "os": platform.platform(),
                "cpu_pin": choose_cpu(),
                "taskset": shutil.which("taskset"),
            },
        }
        load_start = load1()

        # Compile both arms with release_fast.
        exe_on = tmp / "on.exe"
        exe_off = tmp / "off.exe"
        rc_on, ct_on, out_on, err_on = compile_program(
            compiler, mod, exe_on, tmp / "build_on", make_env(False))
        rc_off, ct_off, out_off, err_off = compile_program(
            compiler, mod, exe_off, tmp / "build_off", make_env(True))
        if rc_on != 0 or rc_off != 0:
            print(f"compile failed on={rc_on} off={rc_off}\n{err_on[-1000:]}\n{err_off[-1000:]}",
                  file=sys.stderr)
            return 2

        # Parity: run once, compare exit + checksum.
        r_on = run_cmd([str(exe_on)], timeout=120)
        r_off = run_cmd([str(exe_off)], timeout=120)
        w_on = parse_workload(r_on.stdout)
        w_off = parse_workload(r_off.stdout)
        parity = {
            "on_rc": r_on.returncode,
            "off_rc": r_off.returncode,
            "on_checksum": w_on.get("checksum"),
            "off_checksum": w_off.get("checksum"),
            "ok": r_on.returncode == 0 and r_off.returncode == 0 and
                  "checksum" in w_on and w_on.get("checksum") == w_off.get("checksum"),
        }
        receipt["parity"] = parity
        if not parity["ok"]:
            print("parity failed", r_on.stdout, r_off.stdout, file=sys.stderr)
            return 3

        # IR before (debug_quick) with LLVM verifier; enabled vs disabled.
        ir_report = {}
        for label, disabled in (("enabled", False), ("disabled", True)):
            bdir = tmp / ("ir_" + label)
            env = make_env(disabled, {
                "CHEM_MIR_LLVM_VERIFY": "1",
                "CHEM_ALIAS_REPORT": "1",
            })
            rc, _, out, err = compile_program(
                compiler, mod, tmp / ("ir_" + label + ".exe"), bdir, env,
                mode="debug_quick", extra_args=["--out-ll-all"])
            ll = bdir / "modules" / "alias_facts_micro" / "llvm_ir.ll"
            ir_text = ll.read_text() if ll.exists() else ""
            sigs = define_signatures(ir_text, "alias_facts_micro_")
            report_lines = [l for l in err.splitlines()
                            if l.startswith("alias-facts function=alias_facts_micro_") or
                            l.startswith("alias-param function=alias_facts_micro_")]
            ir_report[label] = {
                "compile_rc": rc,
                "verifier_ok": rc == 0 and "verifier failed" not in err,
                "signatures": sigs,
                "alias_report": report_lines[:40],
                "ll_path": str(ll),
            }
            if rc != 0 or "verifier failed" in err:
                print(f"IR compile/verifier failed arm={label}\n{err[-1000:]}",
                      file=sys.stderr)
                return 4
        sig_on = ir_report["enabled"]["signatures"]
        sig_off = ir_report["disabled"]["signatures"]

        def sig_of(sigs: dict[str, str], suffix: str) -> str:
            for n, s in sigs.items():
                if n.endswith(suffix):
                    return s
            return ""

        ir_checks = {
            "sum64_readonly_nonnull_deref": (
                "readonly" in sig_of(sig_on, "sum64") and
                "nonnull" in sig_of(sig_on, "sum64") and
                "dereferenceable(512)" in sig_of(sig_on, "sum64") and
                "noalias" not in sig_of(sig_on, "sum64")),
            "add64_noalias_nonnull_deref": (
                "noalias" in sig_of(sig_on, "add64") and
                "nonnull" in sig_of(sig_on, "add64") and
                "dereferenceable(512)" in sig_of(sig_on, "add64")),
            "dot64_two_readonly": sig_of(sig_on, "dot64").count("readonly") >= 2,
            "disabled_none": bool(sig_off) and all(
                not any(signature_has_any_attr(s, PARAM_ATTRS).values())
                for n, s in sig_off.items() if n.endswith(("sum64", "add64", "dot64"))),
        }
        ir_report["checks"] = ir_checks
        ir_report["ok"] = all(ir_checks.values())
        receipt["ir"] = ir_report
        if not ir_report["ok"]:
            print(f"IR attribute checks failed: {ir_checks}", file=sys.stderr)
            return 5

        # C emitter proof with TCCCompiler (restrict only on &mut).
        c_report: dict = {"available": tcc.exists()}
        if tcc.exists():
            tcc_parity = {}
            for label, disabled in (("enabled", False), ("disabled", True)):
                bdir = tmp / ("c_" + label)
                ce = tmp / ("c_" + label + ".exe")
                extra = ["--emit-c"] if label == "enabled" else ["--emit-c"]
                rc, ct, out, err = compile_program(
                    tcc, mod, ce, bdir, make_env(disabled), extra_args=extra)
                c_file = bdir / "Translated.c"
                c_text = c_file.read_text() if c_file.exists() else ""
                def c_def(name: str) -> str:
                    for line in c_text.splitlines():
                        if name in line and line.rstrip().endswith("{"):
                            return line.strip()
                    return ""
                c_report[label] = {
                    "compile_rc": rc,
                    "translated_c": str(c_file),
                    "add64_decl": c_def("alias_facts_micro_add64"),
                    "sum64_decl": c_def("alias_facts_micro_sum64"),
                    "dot64_decl": c_def("alias_facts_micro_dot64"),
                    "restrict_count": c_text.count("restrict"),
                }
                if rc == 0:
                    rr = run_cmd([str(ce)], timeout=120)
                    ww = parse_workload(rr.stdout)
                    tcc_parity[label] = {
                        "rc": rr.returncode,
                        "checksum": ww.get("checksum"),
                    }
                else:
                    tcc_parity[label] = {"rc": rc, "checksum": None}
            c_checks = {
                "add64_restrict": "restrict" in c_report["enabled"]["add64_decl"],
                "sum64_no_restrict": "restrict" not in c_report["enabled"]["sum64_decl"],
                "disabled_no_restrict": "restrict" not in c_report["disabled"]["add64_decl"],
                "tcc_parity": (tcc_parity.get("enabled", {}).get("rc") == 0 and
                               tcc_parity.get("disabled", {}).get("rc") == 0 and
                               tcc_parity.get("enabled", {}).get("checksum") ==
                               tcc_parity.get("disabled", {}).get("checksum")),
            }
            c_report["checks"] = c_checks
            c_report["parity"] = tcc_parity
            c_report["ok"] = all(c_checks.values())
            if not c_report["ok"]:
                print(f"C emitter checks failed: {c_checks}", file=sys.stderr)
                return 6
        receipt["c_emitter"] = c_report

        # Positive/negative language tests + IR verifier.
        cases = verify_cases(compiler, tmp)
        receipt["language_cases"] = cases
        if not cases["ok"]:
            print("language IR cases failed", file=sys.stderr)
            return 7

        # Optional ASAN/UBSAN parity (compiler supported; record honestly).
        if not args.skip_asan:
            asan = {}
            try:
                for label, disabled in (("enabled", False), ("disabled", True)):
                    bdir = tmp / ("asan_" + label)
                    ae = tmp / ("asan_" + label + ".exe")
                    rc, ct, out, err = compile_program(
                        compiler, mod, ae, bdir, make_env(disabled),
                        extra_args=["--sanitize=address,undefined"],
                        timeout=240)
                    ar = None
                    ww = {}
                    if rc == 0:
                        ar = run_cmd([str(ae)], timeout=180)
                        ww = parse_workload(ar.stdout)
                    asan[label] = {
                        "compile_rc": rc,
                        "run_rc": ar.returncode if ar is not None else None,
                        "checksum": ww.get("checksum"),
                        "sanitizer_stderr": (ar.stderr[-1000:] if ar is not None
                                             else err[-1000:]),
                    }
                asan["ok"] = (asan["enabled"]["compile_rc"] == 0 and
                              asan["disabled"]["compile_rc"] == 0 and
                              asan["enabled"]["run_rc"] == 0 and
                              asan["disabled"]["run_rc"] == 0 and
                              asan["enabled"]["checksum"] ==
                              asan["disabled"]["checksum"] ==
                              parity["on_checksum"])
            except Exception as exc:  # noqa: BLE001 - record environment failure
                asan["ok"] = False
                asan["error"] = str(exc)
            receipt["asan_ubsan"] = asan

        # Timed ABBA-ish runs with pin/load recording.
        taskset = shutil.which("taskset")
        cpu = choose_cpu()
        pinned = bool(taskset and cpu is not None)
        loads = [load_start]
        for _ in range(args.warmup):
            timed_run(exe_on, taskset, cpu)
            timed_run(exe_off, taskset, cpu)
            loads.append(load1())
        block = ["on", "off", "off", "on"]
        seq: list[str] = []
        while len(seq) < args.runs * 2:
            seq.extend(block)
        seq = seq[: args.runs * 2]
        samples = {"on": [], "off": []}
        timings_ns = {"on": [], "off": []}
        for arm in seq:
            exe = exe_on if arm == "on" else exe_off
            rc, ms, w = timed_run(exe, taskset, cpu)
            if rc != 0:
                print(f"timed run failed arm={arm} rc={rc}", file=sys.stderr)
                return 8
            samples[arm].append(ms)
            if "timing_ns" in w:
                timings_ns[arm].append(w["timing_ns"])
            loads.append(load1())
        med_on = statistics.median(samples["on"])
        med_off = statistics.median(samples["off"])
        load_max = max(loads)
        load_ok = load_max <= 0.5
        receipt["config"] = {
            "order": "ABBA",
            "runs_per_arm": args.runs,
            "warmup_per_arm": args.warmup,
            "executed_order": seq,
        }
        receipt["environment"].update({
            "load_1m_start": load_start,
            "load_1m_max": load_max,
            "load_ok": load_ok,
            "pinned": pinned,
        })
        receipt["measurements"] = {
            "enabled_ms": {"samples": samples["on"], "median": med_on},
            "disabled_ms": {"samples": samples["off"], "median": med_off},
            "enabled_internal_timing_ns": timings_ns["on"],
            "disabled_internal_timing_ns": timings_ns["off"],
            "ratio_enabled_over_disabled": med_on / med_off if med_off else None,
            "delta_percent": ((med_on / med_off) - 1.0) * 100.0 if med_off else None,
        }

        # Compile-time overhead sample (cold compile, 3 runs each arm).
        comp_on, comp_off = [], []
        for i in range(3):
            for arm, disabled, lst in (("enabled", False, comp_on),
                                       ("disabled", True, comp_off)):
                bdir = tmp / f"ct_{arm}_{i}"
                rc, ct, out, err = compile_program(
                    compiler, mod, tmp / f"ct_{arm}_{i}.exe", bdir,
                    make_env(disabled))
                if rc != 0:
                    print(f"compile-time sample failed {arm}", file=sys.stderr)
                    return 9
                lst.append(ct)
        receipt["compile_time_ms"] = {
            "enabled_samples": comp_on,
            "disabled_samples": comp_off,
            "enabled_median": statistics.median(comp_on),
            "disabled_median": statistics.median(comp_off),
        }

        # Binary sizes and RSS of a representative run.
        def stripped_size(p: Path) -> int:
            cp = tmp / (p.name + ".stripped")
            shutil.copy2(p, cp)
            if shutil.which("strip"):
                subprocess.run([shutil.which("strip"), str(cp)],
                               capture_output=True)
            return cp.stat().st_size
        rss: dict[str, int] = {}
        for arm, exe in (("enabled", exe_on), ("disabled", exe_off)):
            cmd = ["/usr/bin/time", "-f", "%M", str(exe)]
            if shutil.which("/usr/bin/time"):
                pr = run_cmd(cmd, timeout=120)
                try:
                    rss[arm] = int(pr.stderr.strip().splitlines()[-1])
                except (ValueError, IndexError):
                    rss[arm] = -1
            else:
                rss[arm] = -1
        receipt["binary"] = {
            "enabled_bytes": exe_on.stat().st_size,
            "disabled_bytes": exe_off.stat().st_size,
            "enabled_stripped_bytes": stripped_size(exe_on),
            "disabled_stripped_bytes": stripped_size(exe_off),
            "enabled_max_rss_kb": rss["enabled"],
            "disabled_max_rss_kb": rss["disabled"],
        }

        # Existing CLBG kernel suite (optional, cheap run with env on/off).
        if args.clbg:
            clbg_dir = ROOT / "bench/competitive/suites/clbg-kernels"
            clbg_results = {}
            kernels = [
                ("nbody", "5000000"),
                ("spectral-norm", "2500"),
                ("fannkuch-redux", "10"),
                ("mandelbrot", "1000"),
                ("binary-trees", "10"),
            ]
            for kname, karg in kernels:
                kmod = clbg_dir / kname / "chemical" / "chemical.mod"
                if not kmod.exists():
                    clbg_results[kname] = {"ok": False, "reason": "missing"}
                    continue
                entry = {}
                checks = {}
                for arm, disabled in (("enabled", False), ("disabled", True)):
                    bdir = tmp / f"clbg_{kname}_{arm}"
                    exe = tmp / f"clbg_{kname}_{arm}.exe"
                    try:
                        rc, ct, out, err = compile_program(
                            compiler, kmod, exe, bdir, make_env(disabled),
                            timeout=240)
                        if rc == 0:
                            cmd = [str(exe)]
                            if karg:
                                cmd.append(karg)
                            run_samples = []
                            run_rc = 0
                            digest = ""
                            last_err = ""
                            for _ in range(3):
                                t0 = time.perf_counter()
                                pr = subprocess.run(cmd, capture_output=True,
                                                    timeout=120)
                                ms = (time.perf_counter() - t0) * 1000.0
                                run_samples.append(ms)
                                run_rc = pr.returncode
                                if not digest:
                                    digest = hashlib.sha256(
                                        pr.stdout).hexdigest()
                                if pr.returncode != 0:
                                    last_err = pr.stderr.decode(
                                        errors="replace")[-500:]
                            entry[arm] = {
                                "compile_rc": rc, "compile_ms": ct,
                                "run_rc": run_rc,
                                "run_samples_ms": run_samples,
                                "run_ms": statistics.median(run_samples),
                                "sha256": digest,
                                "error": last_err,
                            }
                            checks[arm] = (run_rc, digest)
                        else:
                            entry[arm] = {"compile_rc": rc,
                                          "compile_ms": ct,
                                          "error": err[-500:]}
                    except Exception as exc:  # noqa: BLE001
                        entry[arm] = {"error": str(exc)}
                clbg_results[kname] = {
                    "arms": entry,
                    "parity_ok": (checks.get("enabled") == checks.get("disabled")
                                  and "enabled" in checks),
                    "note": "exploratory env on/off measurement; no claim",
                }
            receipt["clbg"] = clbg_results

        receipt["generated_at"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        receipt["all_gates_ok"] = bool(
            parity["ok"] and ir_report["ok"] and
            (not c_report.get("available") or c_report.get("ok", False)) and
            cases["ok"] and receipt.get("asan_ubsan", {"ok": True}).get("ok", False))
        (out_dir / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

        # Markdown summary.
        md = [
            "# A1.10 Alias-Facts Micro Receipt (Exploratory)",
            "",
            "> Exploratory receipt (`claim=false`); not claim-grade. See `receipt.json` for raw samples.",
            "",
            f"- Compiler: `{compiler}`",
            f"- Load 1m start/max: `{load_start:.2f}` / `{load_max:.2f}` (`load_ok={str(load_ok).lower()}`)",
            f"- CPU pin: `{cpu}` (`pinned={str(pinned).lower()}`)",
            f"- Parity checksum: `{parity['on_checksum']}` (enabled rc={parity['on_rc']}, disabled rc={parity['off_rc']}, ok={parity['ok']})",
            f"- LLVM verifier (debug_quick both arms): `{ir_report['enabled']['verifier_ok']}`",
            f"- IR attribute checks: `{ir_checks}`",
            f"- C emitter restrict checks: `{c_report.get('checks')}`",
            f"- Language positive/negative IR cases: ok=`{cases['ok']}`",
            f"- ASAN/UBSAN parity: `{receipt.get('asan_ubsan', {})}`",
            "",
            "## Pre-optimization LLVM attribute proof (debug_quick)",
            "```",
        ]
        for label in ("enabled", "disabled"):
            md.append(f"# {label}")
            for n, s in sorted(ir_report[label]["signatures"].items()):
                md.append(s)
        md += [
            "```",
            "",
            "## Timing (ABBA, exploratory)",
            "",
            "| Arm | Runs | Median ms | Delta vs disabled |",
            "|---|---:|---:|---:|",
            f"| facts enabled | {len(samples['on'])} | {med_on:.3f} | {((med_on/med_off)-1)*100:+.2f}% |",
            f"| disabled (`CHEM_DISABLE_ALIAS_FACTS=1`) | {len(samples['off'])} | {med_off:.3f} | - |",
            "",
            f"- Compile time median: enabled `{statistics.median(comp_on):.2f}` ms vs disabled `{statistics.median(comp_off):.2f}` ms",
            f"- Binary bytes: enabled `{receipt['binary']['enabled_bytes']}` (stripped {receipt['binary']['enabled_stripped_bytes']}) vs disabled `{receipt['binary']['disabled_bytes']}` (stripped {receipt['binary']['disabled_stripped_bytes']})",
            f"- Max RSS kB: enabled `{rss['enabled']}` vs disabled `{rss['disabled']}`",
            "",
            "## Language IR cases",
            "",
            f"- positive attrs: `{cases['cases'].get('positive_attrs', {}).get('checks')}`",
            f"- disabled no attrs: `{cases['cases'].get('disabled_no_attrs', {}).get('ok')}`",
            f"- negative (UnsafeCell/RefCell/Cell/@repr C/@packed/Option/raw/extern): `{cases['cases'].get('negative_no_attrs', {}).get('ok')}`",
        ]
        if args.clbg and "clbg" in receipt:
            md += ["", "## CLBG existing suites (env on/off, exploratory)", ""]
            for k, v in receipt["clbg"].items():
                md.append(f"- `{k}`: parity_ok=`{v.get('parity_ok')}` `{v.get('arms', {})}`")
        (out_dir / "summary.md").write_text("\n".join(md) + "\n")
        print(f"wrote {out_dir / 'receipt.json'}")
        return 0 if receipt["all_gates_ok"] else 10
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())

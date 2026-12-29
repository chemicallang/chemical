#!/usr/bin/env python3
"""Self-tests for feature-usage-audit.py and deletion-gate.sh (A1.24).

Run:
  python3 -m unittest discover -s scripts/tests -p 'test_deletion_gate.py' -v
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPTS = REPO / "scripts"
AUDIT = SCRIPTS / "feature-usage-audit.py"
GATE = SCRIPTS / "deletion-gate.sh"
GATE_PY = SCRIPTS / "deletion_gate.py"
WORKSPACE = REPO.parent

spec = importlib.util.spec_from_file_location("deletion_gate", GATE_PY)
DG = importlib.util.module_from_spec(spec)
spec.loader.exec_module(DG)


def run(cmd, cwd=None, env=None):
    return subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True)


def make_chemical(root: Path, source: str = "public func main() : int { return 0 }\n",
                  extra_files: dict | None = None):
    chem = root / "chemical"
    (chem / "lang" / "libs" / "src").mkdir(parents=True)
    (chem / "lang" / "libs" / "src" / "main.ch").write_text(source, encoding="utf-8")
    (chem / "scripts").mkdir(parents=True)
    (chem / "scripts" / "migrate-to-1.0.py").write_text(
        "#!/usr/bin/env python3\nprint('migration tool')\n", encoding="utf-8")
    (chem / "lang" / "tests" / "migration" / "golden").mkdir(parents=True)
    (chem / "lang" / "tests" / "migration" / "golden" / "before.ch").write_text(
        "func <'a> golden_neg(x : &'a int) : &'a int { return x }\n", encoding="utf-8")
    (chem / "lang" / "tests" / "migration" / "probes").mkdir(parents=True)
    (chem / "lang" / "tests" / "migration" / "probes" / "origin_probe.ch").write_text(
        "func probe(x : &int) : &int { return x }\n", encoding="utf-8")
    (chem / "lang" / "compiled" / "app" / "src").mkdir(parents=True)
    (chem / "lang" / "compiled" / "app" / "src" / "main.ch").write_text(
        "public func main() : int { return 0 }\n", encoding="utf-8")
    (chem / "lang" / "tests" / "negative").mkdir(parents=True)
    (chem / "lang" / "tests" / "negative" / "neg.ch").write_text(
        "func <'neg> bad(x : &'neg int) : &'neg int { return x }\n", encoding="utf-8")
    (chem / "bench" / "competitive" / "results" / "test").mkdir(parents=True)
    (chem / "bench" / "competitive" / "results" / "test" / "receipt.json").write_text(
        json.dumps({"schema": "test-receipt"}) + "\n", encoding="utf-8")
    # Intentional legacy fixtures: explicit baseline for the origin-inference
    # microbenchmark and the frozen pre-A compatibility corpus program.
    (chem / "bench" / "competitive" / "suites" / "micro" / "origin-inference"
     / "chemical-explicit" / "src").mkdir(parents=True)
    (chem / "bench" / "competitive" / "suites" / "micro" / "origin-inference"
     / "chemical-explicit" / "src" / "main.ch").write_text(
        "func <'explicit> bench(x : &'explicit int) : &'explicit int { return x }\n",
        encoding="utf-8")
    (chem / "bench" / "competitive" / "compat-corpus" / "programs"
     / "06_explicit_lifetimes" / "src").mkdir(parents=True)
    (chem / "bench" / "competitive" / "compat-corpus" / "programs"
     / "06_explicit_lifetimes" / "src" / "main.ch").write_text(
        "func <'compat> frozen(x : &'compat int) : &'compat int { return x }\n",
        encoding="utf-8")
    if extra_files:
        for rel, content in extra_files.items():
            p = chem / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(content, encoding="utf-8")
    # git repo so the gate can resolve a current commit
    run(["git", "init", "-q"], cwd=chem)
    run(["git", "add", "-A"], cwd=chem)
    run(["git", "-c", "user.email=test@example.invalid", "-c", "user.name=Test",
         "commit", "-q", "-m", "fixture"], cwd=chem)
    head = run(["git", "rev-parse", "HEAD"], cwd=chem).stdout.strip()
    return chem, head


def write_ledger(root: Path, decisions: dict | None = None, path: Path | None = None):
    """decisions: OD -> dict(decision,date,evidence,rollback) or None for pending."""
    rows = [
        ("OD-03", "call modes", "f(move x)"),
        ("OD-05", "linear std", "Fd/Task"),
        ("OD-06", "closures", "implicit escape"),
        ("OD-09", "caps", "chemical.mod caps"),
        ("OD-19", "drastic changes", "any removal"),
        ("OD-20", "deletion gate", "any removal"),
        ("OD-21", "lifetimes", "<'a>/for<'a>/T: 'a"),
    ]
    lines = [
        "# Owner Decisions",
        "",
        "| ID | Proposal / scope | Affected syntax / API / ABI | Evidence links | Owner decision | Date | Rollback |",
        "|---|---|---|---|---|---|---|",
    ]
    for od, proposal, affected in rows:
        d = (decisions or {}).get(od)
        if d is None:
            decision, date, evidence, rollback = "**pending — no approval given**", "—", "pending", "Keep legacy accepted"
        else:
            decision = d.get("decision", "approved")
            date = d.get("date", "2026-12-26")
            evidence = d.get("evidence", "docs/evidence/deletion-gate/lifetimes/migration-report.json")
            rollback = d.get("rollback", "Revert deletion commit; keep legacy accepted")
        lines.append(
            f"| {od} | {proposal} | {affected} | {evidence} | {decision} | {date} | {rollback} |"
        )
    p = path or (root / "docs" / "memory-safety-owner-decisions.md")
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return p


def approved_decisions():
    return {od: {} for od in ("OD-03", "OD-05", "OD-06", "OD-09", "OD-19", "OD-20", "OD-21")}


def audit_json(chemical: Path, feature="lifetimes"):
    proc = run([sys.executable, str(AUDIT), "--feature", feature,
                "--root", str(chemical), "--json"])
    data = json.loads(proc.stdout) if proc.stdout.strip() else None
    return proc, data


def write_evidence(root: Path, chemical: Path, head: str, feature="lifetimes",
                   mutate=None):
    ev = root / "docs" / "evidence" / "deletion-gate" / feature
    ev.mkdir(parents=True, exist_ok=True)
    proc, data = audit_json(chemical, feature)
    digest = DG.canonical_audit_digest(data) if data else "0" * 64
    feats = data["features"][feature] if data else {}
    report_md = (
        f"# Migration report — {feature}\n\n"
        f"All first-party libraries, examples, apps, tests, benchmarks, probes, and "
        f"templates were migrated off legacy {feature} syntax while the legacy feature "
        f"remained accepted. No production exclusions; only the enumerated negative, "
        f"migration, explicit-microbenchmark-baseline, and frozen-compat-corpus fixtures "
        f"intentionally retain legacy syntax.\n"
    )
    report_json = {
        "schema": "chemical-deletion-gate.migration-report.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "areas": {
            area: {"status": "passed", "total": 1, "migrated": 1}
            for area in DG.REQUIRED_AREAS
        },
        "files_total": len(DG.REQUIRED_AREAS),
        "files_migrated": len(DG.REQUIRED_AREAS),
        "loc_migrated": 10,
        "unmigrated": [],
        "exclusions": [
            {"path": "lang/tests/negative", "reason": "intentional negative fixture"},
            {"path": "lang/tests/migration", "reason": "migration golden corpus fixture"},
            {"path": "bench/competitive/suites/micro/origin-inference/chemical-explicit/src/main.ch",
             "reason": "explicit-lifetime baseline for explicit-vs-inferred microbenchmark"},
            {"path": "bench/competitive/compat-corpus/programs/06_explicit_lifetimes/src/main.ch",
             "reason": "frozen pre-A compatibility corpus explicit-lifetime program"},
        ],
        "migration_tool": {
            "command": "python3 scripts/migrate-to-1.0.py --check",
            "idempotent": True,
            "golden_corpus_passed": True,
        },
    }
    compile_matrix = {
        "schema": "chemical-deletion-gate.compile-matrix.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "matrix": {
            group: {
                "tcc": {"status": "passed", "compiled": 1, "total": 1, "failed": 0},
                "llvm": {"status": "passed", "compiled": 1, "total": 1, "failed": 0},
            }
            for group in DG.REQUIRED_COMPILE_GROUPS
        },
        "failures": [],
    }
    golden = {
        "schema": "chemical-deletion-gate.migration-golden.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "tool": {
            "path": "scripts/migrate-to-1.0.py",
            "command": "python3 scripts/migrate-to-1.0.py --check",
            "exit_code": 0,
        },
        "golden_corpus": {
            "path": "lang/tests/migration",
            "cases": 1,
            "passed": 1,
            "failed": 0,
        },
        "idempotent": True,
        "compile_parity": True,
        "run_parity": True,
    }
    parity = {
        "schema": "chemical-deletion-gate.benchmark-parity.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "max_regression_pct": 5.0,
        "receipts": [
            {
                "suite": "clbg-kernels",
                "workload": "nbody",
                "path": "bench/competitive/results/test/receipt.json",
                "status": "passed",
                "parity_ok": True,
                "regression_pct": 1.2,
            }
        ],
    }
    probes = {
        "schema": "chemical-deletion-gate.probes.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "probes": [
            {
                "path": "lang/tests/migration/probes/origin_probe.ch",
                "uses_replacement": True,
                "uses_legacy": False,
                "tcc": "passed",
                "llvm": "passed",
            }
        ],
        "apps": [
            {
                "path": "lang/compiled/app/src/main.ch",
                "uses_replacement": True,
                "uses_legacy": False,
                "tcc": "passed",
                "llvm": "passed",
            }
        ],
        "sanitizers": {
            "asan": "passed",
            "ubsan": "passed",
            "tsan": "not_applicable",
            "tsan_reason": "probe and app are single-threaded",
        },
    }
    usage = {
        "schema": "chemical-deletion-gate.usage-audit.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "exit_code": 0,
        "total_uses": 0,
        "files_with_uses": 0,
        "files_scanned": feats.get("files_scanned", 0),
        "audit_digest": digest,
    }
    strict = {
        "schema": "chemical-deletion-gate.strict-mode.v1",
        "feature": feature,
        "commit": head,
        "status": "passed",
        "command": "./scripts/test.sh --tcc --negative --deny-legacy-lifetimes",
        "exit_code": 0,
        "zero_legacy_uses": True,
        "log": "strict mode: 0 legacy lifetime uses",
    }
    docs = {
        "migration-report.md": report_md,
        "migration-report.json": json.dumps(report_json, indent=2),
        "compile-matrix.json": json.dumps(compile_matrix, indent=2),
        "migration-golden.json": json.dumps(golden, indent=2),
        "benchmark-parity.json": json.dumps(parity, indent=2),
        "probes.json": json.dumps(probes, indent=2),
        "usage-audit.json": json.dumps(usage, indent=2),
        "strict-mode.json": json.dumps(strict, indent=2),
    }
    if mutate:
        mutate(docs, ev)
    for name, content in docs.items():
        if content is not None:
            (ev / name).write_text(content, encoding="utf-8")
    return ev


def gate(root: Path, ledger: Path, chemical: Path, evidence: Path | None = None,
         feature="lifetimes", extra=None, env=None):
    cmd = [str(GATE), "--feature", feature, "--root", str(root),
           "--chemical", str(chemical), "--owner-ledger", str(ledger)]
    if evidence is not None:
        cmd += ["--evidence-dir", str(evidence)]
    if extra:
        cmd += extra
    return run(cmd, env=env)


class AuditTests(unittest.TestCase):
    def test_comments_strings_chars_and_templates_ignored(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "lang" / "libs" / "src").mkdir(parents=True)
            (root / "lang" / "libs" / "src" / "clean.ch").write_text(
                "// <'a> &'a int\n"
                "/* struct S<'a> { r : &'a int } */\n"
                "var s = \"< \\'a > &\\'a T for<\\'b>\"\n"
                "var c = 'a'\n"
                "var esc = '\\''\n"
                "var tmpl = `literal 'x' ${1 + 2}`\n"
                "func ok(x : &int) : int { return *x }\n",
                encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--feature", "lifetimes",
                        "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 0, proc.stderr)
            data = json.loads(proc.stdout)
            self.assertEqual(data["features"]["lifetimes"]["total_uses"], 0)

            (root / "lang" / "libs" / "src" / "legacy.ch").write_text(
                "func <'a> get(x : &'a int) : &'a int { return x }\n",
                encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--feature", "lifetimes",
                        "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 1)
            data = json.loads(proc.stdout)
            feat = data["features"]["lifetimes"]
            self.assertGreater(feat["total_uses"], 0)
            self.assertIn("binder", feat["uses_by_category"])
            self.assertIn("reference", feat["uses_by_category"])

    def test_detects_lifetime_in_template_interpolation(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "lang" / "libs").mkdir(parents=True)
            (root / "lang" / "libs" / "t.ch").write_text(
                "var x = `text ${func <'z> f(a : &'z int) : int { return *a }(1)}`\n",
                encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 1, proc.stdout)
            data = json.loads(proc.stdout)
            self.assertGreater(data["features"]["lifetimes"]["total_uses"], 0)

    def test_fixture_exclusion_default_and_explicit(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "lang" / "libs").mkdir(parents=True)
            (root / "lang" / "tests" / "negative").mkdir(parents=True)
            (root / "lang" / "tests" / "migration").mkdir(parents=True)
            (root / "lang" / "libs" / "clean.ch").write_text(
                "public func main() : int { return 0 }\n", encoding="utf-8")
            (root / "lang" / "tests" / "negative" / "neg.ch").write_text(
                "func <'bad> f(x : &'bad int) : &'bad int { return x }\n", encoding="utf-8")
            (root / "lang" / "tests" / "migration" / "gold.ch").write_text(
                "func <'mig> f(x : &'mig int) : &'mig int { return x }\n", encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 0, proc.stdout)
            self.assertEqual(json.loads(proc.stdout)["features"]["lifetimes"]["total_uses"], 0)
            proc = run([sys.executable, str(AUDIT), "--root", str(root),
                        "--fixtures", "--json"])
            self.assertEqual(proc.returncode, 1)
            feat = json.loads(proc.stdout)["features"]["lifetimes"]
            self.assertEqual(feat["uses_by_area"].get("lang/tests"), 6)
            self.assertEqual(feat["uses_by_area"].get("lang/libs", 0), 0)
            # With fixtures requested, an explicit --exclude hides only what was named.
            proc = run([sys.executable, str(AUDIT), "--root", str(root),
                        "--fixtures", "--exclude", "lang/tests/negative", "--json"])
            self.assertEqual(proc.returncode, 1)
            feat = json.loads(proc.stdout)["features"]["lifetimes"]
            self.assertEqual(feat["uses_by_area"].get("lang/tests"), 3)

    def test_bench_legacy_fixture_exclusions_default_and_explicit(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "lang" / "libs").mkdir(parents=True)
            (root / "lang" / "libs" / "clean.ch").write_text(
                "public func main() : int { return 0 }\n", encoding="utf-8")
            explicit = (root / "bench" / "competitive" / "suites" / "micro"
                        / "origin-inference" / "chemical-explicit" / "src")
            compat = (root / "bench" / "competitive" / "compat-corpus" / "programs"
                      / "06_explicit_lifetimes" / "src")
            explicit.mkdir(parents=True)
            compat.mkdir(parents=True)
            (explicit / "main.ch").write_text(
                "func <'b> f(x : &'b int) : &'b int { return x }\n", encoding="utf-8")
            (compat / "main.ch").write_text(
                "func <'c> g(x : &'c int) : &'c int { return x }\n", encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 0, proc.stdout)
            data = json.loads(proc.stdout)
            self.assertEqual(data["features"]["lifetimes"]["total_uses"], 0)
            self.assertEqual(
                data["default_fixture_excludes"],
                DG.ALLOWED_FIXTURE_EXCLUSIONS,
            )
            proc = run([sys.executable, str(AUDIT), "--root", str(root),
                        "--fixtures", "--json"])
            self.assertEqual(proc.returncode, 1, proc.stdout)
            feat = json.loads(proc.stdout)["features"]["lifetimes"]
            self.assertEqual(feat["files_with_uses"], 2)
            self.assertEqual(feat["uses_by_area"].get("bench/competitive"), 6)

    def test_empty_scan_unimplemented_and_bad_root_fail_closed(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "empty").mkdir()
            proc = run([sys.executable, str(AUDIT), "--root", str(root / "empty")])
            self.assertEqual(proc.returncode, 2)
            proc = run([sys.executable, str(AUDIT), "--root", str(root / "missing")])
            self.assertEqual(proc.returncode, 2)

            (root / "lang" / "libs").mkdir(parents=True)
            (root / "lang" / "libs" / "a.ch").write_text("func main() {}\n", encoding="utf-8")
            proc = run([sys.executable, str(AUDIT), "--feature", "call-modes",
                        "--root", str(root)])
            self.assertEqual(proc.returncode, 2)
            proc = run([sys.executable, str(AUDIT), "--feature", "bogus",
                        "--root", str(root)])
            self.assertEqual(proc.returncode, 2)

    def test_binary_and_non_utf8_skipped(self):
        with tempfile.TemporaryDirectory(prefix="chem-audit-") as td:
            root = Path(td)
            (root / "lang" / "libs").mkdir(parents=True)
            (root / "lang" / "libs" / "clean.ch").write_text(
                "func main() {}\n", encoding="utf-8")
            (root / "lang" / "libs" / "bad.ch").write_bytes(b"\xff\xfe\x00'binary <'a>")
            proc = run([sys.executable, str(AUDIT), "--root", str(root), "--json"])
            self.assertEqual(proc.returncode, 0, proc.stdout)
            feat = json.loads(proc.stdout)["features"]["lifetimes"]
            self.assertEqual(feat["files_skipped"], 1)

    def test_audit_self_test(self):
        proc = run([sys.executable, str(AUDIT), "--self-test"])
        self.assertEqual(proc.returncode, 0, proc.stderr)


class GateTests(unittest.TestCase):
    def test_all_pass_is_ready(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, approved_decisions())
            ev = write_evidence(root, chem, head)
            # Negative fixture intentionally retains legacy syntax and is excluded.
            proc = gate(root, ledger, chem, ev, extra=["--json"])
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            data = json.loads(proc.stdout)
            self.assertTrue(data["ready"])
            self.assertEqual(data["verdict"], "READY")
            self.assertEqual(data["summary"]["legacy_uses"], 0)

            # dry-run is also READY but must not modify the checkout/evidence.
            before = {str(p): p.stat().st_mtime_ns for p in chem.rglob("*") if p.is_file()}
            proc = gate(root, ledger, chem, ev, extra=["--dry-run"])
            self.assertEqual(proc.returncode, 0, proc.stdout)
            after = {str(p): p.stat().st_mtime_ns for p in chem.rglob("*") if p.is_file()}
            self.assertEqual(before, after)

    def test_pending_ledger_fails_even_with_full_evidence(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, {})  # all pending
            ev = write_evidence(root, chem, head)
            proc = gate(root, ledger, chem, ev)
            self.assertEqual(proc.returncode, 1)
            self.assertIn("NOT READY", proc.stdout)
            self.assertIn("pending", proc.stdout)

    def test_one_missing_approval_row_fails(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            decisions = approved_decisions()
            del decisions["OD-21"]
            ledger = write_ledger(root, decisions)
            ev = write_evidence(root, chem, head)
            proc = gate(root, ledger, chem, ev)
            self.assertEqual(proc.returncode, 1)
            self.assertIn("OD-21", proc.stdout)

    def test_rejected_deferred_blank_bad_date_placeholder_fail(self):
        cases = [
            {"decision": "rejected"},
            {"decision": "deferred"},
            {"decision": ""},
            {"decision": "approved (yes)"},
            {"decision": "**approved**", "date": "—"},
            {"decision": "**approved**", "date": "TBD"},
            {"decision": "**approved**", "date": "2026-02-30"},
            {"decision": "**approved**", "evidence": "—"},
            {"decision": "**approved**", "rollback": ""},
            {"decision": "**approved**", "rollback": "TBD"},
        ]
        for bad in cases:
            with self.subTest(bad=bad), tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
                root = Path(td)
                chem, head = make_chemical(root)
                decisions = approved_decisions()
                decisions["OD-21"] = bad
                ledger = write_ledger(root, decisions)
                ev = write_evidence(root, chem, head)
                proc = gate(root, ledger, chem, ev)
                self.assertEqual(proc.returncode, 1, bad)

    def test_approved_ledger_with_legacy_use_fails(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(
                root,
                extra_files={"lang/libs/src/legacy.ch":
                             "func <'a> bad(x : &'a int) : &'a int { return x }\n"})
            ledger = write_ledger(root, approved_decisions())
            ev = write_evidence(root, chem, head)
            proc = gate(root, ledger, chem, ev, extra=["--json"])
            self.assertEqual(proc.returncode, 1)
            data = json.loads(proc.stdout)
            self.assertFalse(data["checks"]["zero_legacy_usage"]["passed"])
            self.assertGreater(data["summary"]["legacy_uses"], 0)

    def test_approved_clean_missing_evidence_fails(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, approved_decisions())
            ev = root / "docs" / "evidence" / "deletion-gate" / "lifetimes"
            proc = gate(root, ledger, chem, ev)
            self.assertEqual(proc.returncode, 1)
            self.assertIn("NOT READY", proc.stdout)
            self.assertIn("evidence directory not found", proc.stdout)

    def test_stale_commit_and_failed_statuses_fail(self):
        def stale(docs, ev):
            d = json.loads(docs["compile-matrix.json"])
            d["commit"] = "0" * 40
            docs["compile-matrix.json"] = json.dumps(d)

        def pending(docs, ev):
            d = json.loads(docs["migration-report.json"])
            d["status"] = "pending"
            docs["migration-report.json"] = json.dumps(d)

        def failed_llvm(docs, ev):
            d = json.loads(docs["compile-matrix.json"])
            d["matrix"]["libs"]["llvm"] = {"status": "failed", "compiled": 0,
                                            "total": 1, "failed": 1}
            docs["compile-matrix.json"] = json.dumps(d)

        def placeholder(docs, ev):
            docs["migration-report.md"] = "TODO fill this report\n"

        for mutate in (stale, pending, failed_llvm, placeholder):
            with self.subTest(mutate=mutate.__name__), tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
                root = Path(td)
                chem, head = make_chemical(root)
                ledger = write_ledger(root, approved_decisions())
                ev = write_evidence(root, chem, head, mutate=mutate)
                proc = gate(root, ledger, chem, ev)
                self.assertEqual(proc.returncode, 1, proc.stdout)

    def test_evidence_consistency_failures(self):
        def nonfixture_exclusion(docs, ev):
            d = json.loads(docs["migration-report.json"])
            d["exclusions"].append({"path": "lang/libs/src", "reason": "skip std"})
            docs["migration-report.json"] = json.dumps(d)

        def fixture_parent_exclusion_not_allowed(docs, ev):
            d = json.loads(docs["migration-report.json"])
            d["exclusions"].append({
                "path": "bench/competitive/suites/micro/origin-inference/chemical-explicit",
                "reason": "attempt to exclude a broader directory",
            })
            docs["migration-report.json"] = json.dumps(d)

        def fixture_sibling_file_not_allowed(docs, ev):
            d = json.loads(docs["migration-report.json"])
            d["exclusions"].append({
                "path": "bench/competitive/compat-corpus/programs/06_explicit_lifetimes/src/other.ch",
                "reason": "attempt to exclude a non-enumerated file",
            })
            docs["migration-report.json"] = json.dumps(d)

        def unmigrated(docs, ev):
            d = json.loads(docs["migration-report.json"])
            d["unmigrated"] = ["lang/libs/src/main.ch"]
            docs["migration-report.json"] = json.dumps(d)

        def unexplained_regression(docs, ev):
            d = json.loads(docs["benchmark-parity.json"])
            d["receipts"][0]["regression_pct"] = 9.5
            docs["benchmark-parity.json"] = json.dumps(d)

        def probe_legacy(docs, ev):
            d = json.loads(docs["probes.json"])
            d["apps"][0]["uses_legacy"] = True
            docs["probes.json"] = json.dumps(d)

        def stale_usage_digest(docs, ev):
            d = json.loads(docs["usage-audit.json"])
            d["audit_digest"] = "f" * 64
            docs["usage-audit.json"] = json.dumps(d)

        def missing_strict(docs, ev):
            docs["strict-mode.json"] = None

        def stale_usage_scan(docs, ev):
            d = json.loads(docs["usage-audit.json"])
            d["files_scanned"] = 9999
            docs["usage-audit.json"] = json.dumps(d)

        for mutate in (nonfixture_exclusion, fixture_parent_exclusion_not_allowed,
                       fixture_sibling_file_not_allowed, unmigrated, unexplained_regression,
                       probe_legacy, stale_usage_digest, missing_strict, stale_usage_scan):
            with self.subTest(mutate=mutate.__name__), tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
                root = Path(td)
                chem, head = make_chemical(root)
                ledger = write_ledger(root, approved_decisions())
                ev = write_evidence(root, chem, head, mutate=mutate)
                proc = gate(root, ledger, chem, ev)
                self.assertEqual(proc.returncode, 1, proc.stdout)

    def test_explained_over_5pct_regression_allowed(self):
        def explained(docs, ev):
            d = json.loads(docs["benchmark-parity.json"])
            d["receipts"][0]["regression_pct"] = 7.5
            d["receipts"][0]["explanation"] = "documented host-load outlier reviewed by auditor"
            docs["benchmark-parity.json"] = json.dumps(d)

        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, approved_decisions())
            ev = write_evidence(root, chem, head, mutate=explained)
            proc = gate(root, ledger, chem, ev)
            self.assertEqual(proc.returncode, 0, proc.stdout)

    def test_no_owner_decision_bypass_and_env_ignored(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, {})  # pending
            ev = write_evidence(root, chem, head)
            # Unknown bypass flag is rejected as a usage error.
            proc = gate(root, ledger, chem, ev,
                        extra=["--owner-decision", "approved"])
            self.assertEqual(proc.returncode, 2)
            env = dict(os.environ)
            env["OWNER_DECISION"] = "approved"
            env["CHEM_OWNER_DECISION"] = "approved"
            proc = gate(root, ledger, chem, ev, env=env)
            self.assertEqual(proc.returncode, 1)
            self.assertIn("pending", proc.stdout)

    def test_report_written_and_nonzero_on_not_ready(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            ledger = write_ledger(root, {})
            rep = root / "out" / "gate-report.txt"
            proc = gate(root, ledger, chem, None, extra=["--report", str(rep)])
            self.assertEqual(proc.returncode, 1)
            self.assertTrue(rep.exists())
            self.assertIn("NOT READY", rep.read_text(encoding="utf-8"))

    def test_unimplemented_feature_fails_closed(self):
        with tempfile.TemporaryDirectory(prefix="chem-gate-") as td:
            root = Path(td)
            chem, head = make_chemical(root)
            decisions = approved_decisions()
            ledger = write_ledger(root, decisions)
            ev = root / "docs" / "evidence" / "deletion-gate" / "call-modes"
            ev.mkdir(parents=True)
            proc = gate(root, ledger, chem, ev, feature="call-modes")
            self.assertEqual(proc.returncode, 1)
            self.assertIn("NOT READY", proc.stdout)
            self.assertIn("not implemented", proc.stdout)

    def test_current_workspace_is_not_ready(self):
        proc = run([str(GATE), "--feature", "lifetimes", "--dry-run", "--json"],
                   cwd=REPO)
        self.assertEqual(proc.returncode, 1, proc.stderr)
        data = json.loads(proc.stdout)
        self.assertFalse(data["ready"])
        self.assertEqual(data["verdict"], "NOT READY")
        self.assertFalse(data["checks"]["owner_approval"]["passed"])
        # The first-party tree is migrated now, so usage is clean while the
        # removal gate still stays closed on owner approval and evidence.
        self.assertTrue(data["checks"]["zero_legacy_usage"]["passed"])
        self.assertEqual(data["summary"]["legacy_uses"], 0)
        self.assertFalse(data["checks"]["evidence_bundle"]["passed"])


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Stdlib unittest checks for the competitive harness (in addition to `run.py self-test`)."""
import copy
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

HARNESS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HARNESS))
import run as H  # noqa: E402


class HarnessUnitTests(unittest.TestCase):
    def test_targets_cover_plan_suites_and_bend_excluded(self):
        t = H.load_json(H.TARGETS_PATH)
        suites = t["suites"]
        for name in ("clbg-kernels", "json", "zlib", "lz4", "image", "compile-scale",
                     "goose", "goose-evaluations", "safety-overhead", "micro",
                     "size-rss-startup", "ui", "harness-smoke"):
            self.assertIn(name, suites)
        self.assertEqual(len(suites["clbg-kernels"]["workloads"]), 5)
        self.assertEqual(len(suites["goose"]["workloads"]), 16)
        self.assertEqual(len(suites["goose-evaluations"]["workloads"]), 4)
        self.assertFalse(t["excluded"]["bend"]["runtime_comparison"])
        self.assertEqual(t["excluded"]["bend"]["status"], "excluded-design-only")

    def test_pins_parse_and_goose_sha_pinned(self):
        pins = H.load_toml(H.PINS_PATH)
        goose = pins["rivals"]["goose"]
        self.assertRegex(goose["archive"]["sha256"], r"^[0-9a-f]{64}$")
        self.assertFalse(pins["rivals"]["bend"]["runtime_comparison"])
        self.assertTrue(pins["rivals"]["bend"]["provision"] is False)

    def test_order_balanced(self):
        for order in ("ABBA", "random"):
            for runs in (1, 2, 9, 10, 11, 20):
                seq = H.generate_order(runs, order, 1234)
                self.assertEqual(len(seq), 2 * runs)
                self.assertEqual(seq.count("chemical"), runs)
                self.assertEqual(seq.count("rival"), runs)

    def test_token_audit_comments_ignored_unsafe_caught(self):
        clean = H.strip_comments_and_strings('// unsafe is only a comment\nvar x = "unsafe"\n')
        self.assertEqual(len(H.UNSAFE_TOKEN_RE.findall(clean)), 0)
        dirty = H.strip_comments_and_strings("func f() { unsafe { x = 1 } }")
        self.assertEqual(len(H.UNSAFE_TOKEN_RE.findall(dirty)), 1)
        self.assertEqual(len(H.FFI_TOKEN_RE.findall("@extern\npublic func f()")), 1)

    def test_schema_requires_core_fields(self):
        schema = H.load_json(H.SCHEMA_PATH)
        for key in ("suite", "workload", "tier", "compiler", "environment",
                    "config", "parity", "measurements", "ratio", "aa_control",
                    "safety", "target_evaluation", "claim", "artifacts"):
            self.assertIn(key, schema["required"])
        errs = H.validate_schema({}, schema)
        self.assertTrue(errs)

    def test_target_evaluation_loss_is_honest(self):
        t = H.load_json(H.TARGETS_PATH)
        te = H.evaluate_targets(
            t, "clbg-kernels", "spectral-norm",
            {"median_ms": 400.0, "peak_rss_mib": 1.0, "stripped_bytes": 80 * 1024},
            {"median": 1.2}, "strict-1to1", "ok",
        )
        self.assertTrue(te["evaluated"])
        self.assertFalse(te["met"])
        self.assertFalse(te["claim_eligible"])
        self.assertTrue(any(not c["met"] for c in te["checks"]))

    def test_runtime_audit_classifies_hidden_symbol(self):
        gcc = shutil.which("gcc") or shutil.which("clang")
        if not gcc:
            self.skipTest("no host C compiler")
        with tempfile.TemporaryDirectory(prefix="chem-harm-") as td:
            src = Path(td) / "x.c"
            binp = Path(td) / "x.bin"
            src.write_text(
                "#include <stdio.h>\n"
                "__attribute__((noinline)) int scheduler_run(int x) { return x + 1; }\n"
                "int main(void) { printf(\"%d\\n\", scheduler_run(1)); return 0; }\n")
            import subprocess
            subprocess.run([gcc, str(src), "-O0", "-o", str(binp)], check=True,
                           capture_output=True)
            audit = H.audit_runtime_binary(binp)
            self.assertFalse(audit["ok"])
            self.assertTrue(any("scheduler" in s for s in audit["forbidden_runtime_symbols"]))

    def test_python_sources_compile(self):
        import py_compile
        for p in H.HARNESS_DIR.glob("*.py"):
            py_compile.compile(str(p), doraise=True)


if __name__ == "__main__":
    unittest.main()

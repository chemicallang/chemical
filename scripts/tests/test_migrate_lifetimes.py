#!/usr/bin/env python3
"""A1.23 tests for scripts/migrate-lifetimes.py + golden/strict compiler fixtures.

Run:
  python3 -m unittest discover -s scripts/tests -p 'test_migrate_lifetimes.py' -v

Golden fixtures live under lang/tests/migration/lifetimes/cases/<case>/{before,after}.ch.
Strict-mode fixtures live under lang/tests/migration/lifetimes/strict/*.ch.
Compiler tests use cmake-build-debug/TCCCompiler unless CHEMICAL_COMPILER is set.
"""
from __future__ import annotations

import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "scripts" / "migrate-lifetimes.py"
GOLDEN = REPO / "lang" / "tests" / "migration" / "lifetimes" / "cases"
MANUAL = REPO / "lang" / "tests" / "migration" / "lifetimes" / "manual_review"
STRICT = REPO / "lang" / "tests" / "migration" / "lifetimes" / "strict"


def load_migration_module():
    spec = importlib.util.spec_from_file_location("migrate_lifetimes", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    # dataclasses (Python 3.14+) expects the module to be registered.
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


MIG = load_migration_module()


def compiler_path() -> Path:
    override = os.environ.get("CHEMICAL_COMPILER")
    if override:
        p = Path(override)
    else:
        p = REPO / "cmake-build-debug" / "TCCCompiler"
    if not p.is_file():
        raise unittest.SkipTest(f"compiler binary not built: {p}")
    return p


def compile_run(source: Path, workdir: Path, strict: bool = False) -> tuple[int, int, str]:
    compiler = compiler_path()
    out = workdir / (source.stem + ("_strict.bin" if strict else "_default.bin"))
    # Ensure unique output names for same stem from different dirs.
    if out.exists():
        out.unlink()
    cmd = [str(compiler), str(source), "--no-cache"]
    if strict:
        cmd.append("--deny-legacy-lifetimes")
    cmd += ["-o", str(out)]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
    combined = res.stdout + res.stderr
    if res.returncode != 0:
        return res.returncode, -1, combined
    run_res = subprocess.run([str(out)], capture_output=True, text=True, timeout=60)
    return res.returncode, run_res.returncode, combined + run_res.stdout + run_res.stderr


class MigrationTransformTests(unittest.TestCase):
    def test_functions_binders_references_generics(self):
        src = (
            "// keep &'a comment \"&'a string\"\n"
            "func <'a> keep(x : &'a int) : &'a int { return x }\n"
            "func <'a, T> first(x : &'a T, n : int) : &'a T { return x }\n"
            "func <T, 'a, U> mid(n : int, x : &'a U) : &'a U { return x }\n"
            "func <T> static_ok(x : T) : int where T : 'static { return 0 }\n"
        )
        expected = (
            "// keep &'a comment \"&'a string\"\n"
            "func keep(x : &int) : &int { return x }\n"
            "func <T> first(x : &T, n : int) : &T { return x }\n"
            "func <T, U> mid(n : int, x : &U) : &U { return x }\n"
            "func <T> static_ok(x : T) : int where T : 'static { return 0 }\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, expected)
        self.assertEqual(MIG.migrate_text(out), (out, []))

    def test_struct_impl_and_generic_arguments(self):
        src = (
            "struct View<'a, T> {\n"
            "    var p : &'a T\n"
            "}\n"
            "impl<'a, T> Getter for View<'a, T> {\n"
            "    func get(&self) : &T { return self.p }\n"
            "}\n"
            "func <'a> call(x : &'a int) : int {\n"
            "    var h = Holder<'a, int> { v : x }\n"
            "    return 0\n"
            "}\n"
        )
        expected = (
            "struct View<T> {\n"
            "    var p : &T\n"
            "}\n"
            "impl<T> Getter for View<T> {\n"
            "    func get(&self) : &T { return self.p }\n"
            "}\n"
            "func call(x : &int) : int {\n"
            "    var h = Holder<int> { v : x }\n"
            "    return 0\n"
            "}\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, expected)
        self.assertEqual(MIG.migrate_text(out), (out, []))

    def test_hrtb_and_static(self):
        src = (
            "var a : for<'a> (v : &'a int) => &'a int = null\n"
            "var b : for<'a, 'b> (x : &'a int, y : &'b int) => int = null\n"
            "func peek(x : &'static int) : int { return *x }\n"
            "struct S { var p : &'static int }\n"
        )
        expected = (
            "var a : (v : &int) => &int = null\n"
            "var b : (x : &int, y : &int) => int = null\n"
            "func peek(x : &'static int) : int { return *x }\n"
            "struct S { var p : &'static int }\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, expected)
        self.assertEqual(MIG.migrate_text(out), (out, []))

    def test_where_clause_and_return_prefix(self):
        src = (
            "func <'a, 'b> f(x : &'a int, n : int) : &'a int where 'a : 'b { return x }\n"
            "func g(x : &int) : &int where 'a : 'b, 'c : 'a { return x }\n"
            "func <T> h(x : T) : int where T : Send + 'a, T : 'static, T : 'b + Sync { return 0 }\n"
            "func drops_all(x : &int) : int where 'a : 'b, T : 'a { return 0 }\n"
            "func method(&self) : 'self string_view { return self.s }\n"
        )
        expected = (
            "func f(x : &int, n : int) : &int { return x }\n"
            "func g(x : &int) : &int { return x }\n"
            "func <T> h(x : T) : int where T : Send, T : 'static, T : Sync { return 0 }\n"
            "func drops_all(x : &int) : int { return 0 }\n"
            "func method(&self) : string_view { return self.s }\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, expected)
        self.assertEqual(MIG.migrate_text(out), (out, []))

    def test_space_separated_struct_and_mut_self_lifetime(self):
        src = (
            "public struct str 'a {\n"
            "    var p : *char\n"
            "}\n"
            "func <'a> f(&mut 'a self) : &'a int { return 0 }\n"
        )
        expected = (
            "public struct str {\n"
            "    var p : *char\n"
            "}\n"
            "func f(&mut self) : &int { return 0 }\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, expected)
        self.assertEqual(MIG.migrate_text(out), (out, []))

    def test_comments_strings_char_literals_untouched(self):
        src = (
            "// func <'a> fake(x : &'a int) : &'a int\n"
            "/* for<'a> (x : &'a int) => &'a int */\n"
            "func keep(x : &int) : &int {\n"
            "    var s = \"&'a where 'a : 'b\"\n"
            "    var c = 'a'\n"
            "    var esc = '\\''\n"
            "    return x\n"
            "}\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(out, src)

    def test_manual_review_needs_from_refuses_rewrite(self):
        src = "func <'a, 'b> pick(x : &'a int, y : &'b int) : &'a int { return x }\n"
        out, issues = MIG.migrate_text(src)
        self.assertEqual(out, src)
        self.assertTrue(issues)
        self.assertIn("@from(x)", issues[0].message)
        self.assertEqual(issues[0].line, 1)

    def test_manual_review_hrtb_narrowing(self):
        src = "var h : for<'a, 'b> (x : &'a int, y : &'b int) => &'a int = null\n"
        out, issues = MIG.migrate_text(src)
        self.assertEqual(out, src)
        self.assertTrue(issues)
        self.assertIn("higher-ranked", issues[0].message)

    def test_unresolved_lifetime_is_reported_not_dropped(self):
        src = "var bad : int = 0\n// path\nvar weird = 'a\n"
        out, issues = MIG.migrate_text(src)
        self.assertEqual(out, src)
        self.assertTrue(issues)
        self.assertIn("unresolved legacy lifetime", issues[0].message)

    def test_existing_from_annotation_allows_multi_input_strip(self):
        src = (
            "@from(x)\n"
            "func <'a, 'b> pick(x : &'a int, y : &'b int) : &'a int { return x }\n"
        )
        out, issues = MIG.migrate_text(src)
        self.assertEqual(issues, [])
        self.assertEqual(
            out,
            "@from(x)\nfunc pick(x : &int, y : &int) : &int { return x }\n",
        )


class MigrationCliTests(unittest.TestCase):
    def run_cli(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            capture_output=True,
            text=True,
            timeout=60,
        )

    def test_dry_run_diff_write_and_idempotence(self):
        before = (GOLDEN / "functions" / "before.ch").read_text(encoding="utf-8")
        after = (GOLDEN / "functions" / "after.ch").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory(prefix="chem-a123-cli-") as td:
            p = Path(td) / "sample.ch"
            p.write_text(before, encoding="utf-8")

            dry = self.run_cli(str(p))
            self.assertEqual(dry.returncode, 0, dry.stdout + dry.stderr)
            self.assertIn("would-migrate", dry.stdout)
            self.assertEqual(p.read_text(encoding="utf-8"), before)

            diff = self.run_cli("--diff", str(p))
            self.assertEqual(diff.returncode, 0, diff.stdout + diff.stderr)
            self.assertIn("---", diff.stdout)
            self.assertIn("+++", diff.stdout)
            self.assertIn("+func keep(x : &int) : &int", diff.stdout)
            self.assertEqual(p.read_text(encoding="utf-8"), before)

            write = self.run_cli("--write", str(p))
            self.assertEqual(write.returncode, 0, write.stdout + write.stderr)
            self.assertEqual(p.read_text(encoding="utf-8"), after)

            again = self.run_cli("--write", str(p))
            self.assertEqual(again.returncode, 0, again.stdout + again.stderr)
            self.assertIn("unchanged", again.stdout)
            self.assertEqual(p.read_text(encoding="utf-8"), after)

    def test_manual_review_file_not_written_and_directory_recursion(self):
        before = (GOLDEN / "functions" / "before.ch").read_text(encoding="utf-8")
        after = (GOLDEN / "functions" / "after.ch").read_text(encoding="utf-8")
        manual = (MANUAL / "needs_from.ch").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory(prefix="chem-a123-dir-") as td:
            root = Path(td)
            (root / "sub").mkdir()
            safe = root / "sub" / "safe.ch"
            bad = root / "manual.ch"
            safe.write_text(before, encoding="utf-8")
            bad.write_text(manual, encoding="utf-8")
            res = self.run_cli("--write", str(root))
            self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
            self.assertIn("manual", res.stdout)
            self.assertIn("@from(x)", res.stdout)
            self.assertEqual(safe.read_text(encoding="utf-8"), after)
            self.assertEqual(bad.read_text(encoding="utf-8"), manual)


    def test_write_entire_golden_corpus_matches_after_and_is_idempotent(self):
        with tempfile.TemporaryDirectory(prefix="chem-a123-corpus-") as td:
            root = Path(td)
            for case in sorted(GOLDEN.iterdir()):
                if not case.is_dir():
                    continue
                dest = root / case.name / "case.ch"
                dest.parent.mkdir(parents=True)
                dest.write_text((case / "before.ch").read_text(encoding="utf-8"), encoding="utf-8")
            first = self.run_cli("--write", str(root))
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            for case in sorted(GOLDEN.iterdir()):
                if not case.is_dir():
                    continue
                got = (root / case.name / "case.ch").read_text(encoding="utf-8")
                want = (case / "after.ch").read_text(encoding="utf-8")
                self.assertEqual(got, want, case.name)
            second = self.run_cli("--write", str(root))
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertNotIn("[write]", second.stdout)
            for case in sorted(GOLDEN.iterdir()):
                if not case.is_dir():
                    continue
                got = (root / case.name / "case.ch").read_text(encoding="utf-8")
                self.assertEqual(got, (case / "after.ch").read_text(encoding="utf-8"))


class GoldenCorpusTests(unittest.TestCase):
    def test_all_golden_cases_transform_idempotently_and_compile(self):
        cases = sorted(p for p in GOLDEN.iterdir() if p.is_dir())
        self.assertGreaterEqual(len(cases), 6)
        with tempfile.TemporaryDirectory(prefix="chem-a123-golden-") as td:
            work = Path(td)
            for case in cases:
                with self.subTest(case=case.name):
                    before_path = case / "before.ch"
                    after_path = case / "after.ch"
                    before = before_path.read_text(encoding="utf-8")
                    after = after_path.read_text(encoding="utf-8")
                    out, issues = MIG.migrate_text(before)
                    self.assertEqual(issues, [])
                    self.assertEqual(out, after)
                    self.assertEqual(MIG.migrate_text(after), (after, []))

                    # Legacy source remains accepted by default mode.
                    rc, run_rc, log = compile_run(before_path, work, strict=False)
                    self.assertEqual(rc, 0, f"legacy default compile failed:\n{log}")
                    self.assertEqual(run_rc, 0, f"legacy default run failed:\n{log}")

                    # Migrated output compiles/runs under strict mode.
                    rc, run_rc, log = compile_run(after_path, work, strict=True)
                    self.assertEqual(rc, 0, f"migrated strict compile failed:\n{log}")
                    self.assertEqual(run_rc, 0, f"migrated strict run failed:\n{log}")

    def test_manual_review_fixtures(self):
        cases = {
            "needs_from.ch": "@from(x)",
            "hrtb_narrow.ch": "higher-ranked",
        }
        for name, expected in cases.items():
            with self.subTest(name=name):
                src = (MANUAL / name).read_text(encoding="utf-8")
                out, issues = MIG.migrate_text(src)
                self.assertEqual(out, src)
                self.assertTrue(issues)
                self.assertIn(expected, " ".join(i.message for i in issues))


class StrictModeCompilerTests(unittest.TestCase):
    def test_strict_positive_origin_inference_from_static(self):
        source = STRICT / "positive_origin_only.ch"
        with tempfile.TemporaryDirectory(prefix="chem-a123-strict-pos-") as td:
            rc, run_rc, log = compile_run(source, Path(td), strict=True)
            self.assertEqual(rc, 0, log)
            self.assertEqual(run_rc, 0, log)

    def test_default_accepts_legacy_and_strict_rejects(self):
        source = STRICT / "legacy_default_ok.ch"
        with tempfile.TemporaryDirectory(prefix="chem-a123-strict-legacy-") as td:
            rc, run_rc, log = compile_run(source, Path(td), strict=False)
            self.assertEqual(rc, 0, f"default legacy compile failed:\n{log}")
            self.assertEqual(run_rc, 0, f"default legacy run failed:\n{log}")
            rc, _, log = compile_run(source, Path(td), strict=True)
            self.assertNotEqual(rc, 0)
            self.assertIn("SAFE-LIFETIME-001", log)
            self.assertIn("--deny-legacy-lifetimes", log)
            self.assertRegex(log, r"legacy_default_ok\.ch:\d+:\d+")

    def test_strict_negative_shapes_have_stable_diagnostic(self):
        expected = {
            "neg_binder.ch": "generic lifetime binder",
            "neg_reference.ch": "reference lifetime annotation",
            "neg_outlives.ch": "where outlives constraint",
            "neg_type_bound.ch": "where type lifetime bound",
            "neg_hrtb.ch": "higher-ranked lifetime binder",
            "neg_generic_arg.ch": "generic lifetime argument",
            "neg_underscore.ch": "legacy lifetime '_'",
            "neg_return_prefix.ch": "return lifetime prefix",
            "neg_struct_space_lifetime.ch": "struct lifetime parameter",
            "neg_self_ref.ch": "reference lifetime annotation",
            "neg_impl_where.ch": "where type lifetime bound",
        }
        with tempfile.TemporaryDirectory(prefix="chem-a123-strict-neg-") as td:
            work = Path(td)
            for name, phrase in expected.items():
                with self.subTest(name=name):
                    source = STRICT / name
                    rc, _, log = compile_run(source, work, strict=True)
                    self.assertNotEqual(rc, 0, f"{name} unexpectedly compiled:\n{log}")
                    self.assertIn("error[SAFE-LIFETIME-001]", log)
                    self.assertIn("--deny-legacy-lifetimes", log)
                    self.assertIn(phrase, log)
                    self.assertRegex(log, re.escape(name) + r":\d+:\d+")


if __name__ == "__main__":
    unittest.main()

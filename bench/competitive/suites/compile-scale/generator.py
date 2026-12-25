#!/usr/bin/env python3
"""Deterministic compile-scale workload generator (P0.8).

Reproduces the research §9.5 / plan §4.2 compile-scale shape:
  * 50 packages in a linear dependency chain (pkg_00 .. pkg_49)
  * strictly monomorphic u64 functions (no generics, traits, macros or async)
  * non-blank source LOC targets for small / medium / large
  * large = 1,045,000 non-blank LOC in .ch (Chemical) or .rs (Rust)

The generator is language-aware so the Chemical and Rust/Cargo workloads have
the same package graph, function count, function bodies (same constants and
operations) and exact non-blank LOC total. Go is NOT generated: go is absent on
this host and the runner records it `unavailable` rather than faking output.

Usage:
  python3 generator.py --language chemical --scale large --salt S --out DIR
  python3 generator.py --language rust --scale small --salt S --out DIR

Outputs manifest.json (tree hashes, counts, edit targets, expected stdout).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

SCHEMA = "chemical-compile-scale-generator.v1"
PACKAGES = 50
ROUNDS = 15
MASK64 = (1 << 64) - 1

# scale -> (files_per_package, functions_per_package, target non-blank source LOC)
SCALES = {
    "small": {"files_per_package": 2, "functions_per_package": 8, "non_blank_loc": 21000},
    "medium": {"files_per_package": 10, "functions_per_package": 80, "non_blank_loc": 210000},
    "large": {"files_per_package": 25, "functions_per_package": 400, "non_blank_loc": 1045000},
}
FUNCS_PER_FILE = {
    "small": 4,
    "medium": 8,
    "large": 16,
}
SHIFT_MIN = 5
SHIFT_MAX = 29


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def derive_u64(salt: str, pkg: int, fn: int, tag: str, idx: int) -> int:
    raw = f"{salt}|{pkg:02d}|{fn:04d}|{tag}|{idx}".encode()
    return int.from_bytes(hashlib.sha256(raw).digest()[:8], "little")


def derive_shift(salt: str, pkg: int, fn: int, k: int) -> int:
    raw = f"{salt}|{pkg:02d}|{fn:04d}|shift|{k}".encode()
    v = int.from_bytes(hashlib.sha256(raw).digest()[:8], "little")
    return SHIFT_MIN + (v % (SHIFT_MAX - SHIFT_MIN + 1))


def function_names(pkg: int, fn: int) -> str:
    return f"pkg_{pkg:02d}_fn_{fn:04d}"


def entry_name(pkg: int) -> str:
    return f"pkg_{pkg:02d}_entry"


class Plan:
    """Language-independent semantic plan shared by Chemical and Rust output."""

    def __init__(self, scale: str, salt: str):
        self.scale = scale
        self.salt = salt
        cfg = SCALES[scale]
        self.packages = PACKAGES
        self.funcs_per_package = cfg["functions_per_package"]
        self.files_per_package = cfg["files_per_package"]
        self.funcs_per_file = FUNCS_PER_FILE[scale]
        self.function_count = PACKAGES * self.funcs_per_package
        self.target_loc = cfg["non_blank_loc"]
        assert self.funcs_per_package == self.files_per_package * self.funcs_per_file
        # extras_count[global_fn_index] filled after layout overhead is known.
        self.extras_count = [0] * self.function_count

    def global_fn(self, pkg: int, fn: int) -> int:
        return pkg * self.funcs_per_package + fn

    def c0(self, pkg: int, fn: int) -> int:
        return derive_u64(self.salt, pkg, fn, "c0", 0)

    def round_mul(self, pkg: int, fn: int, k: int) -> int:
        return derive_u64(self.salt, pkg, fn, "mul", k)

    def round_shift(self, pkg: int, fn: int, k: int) -> int:
        return derive_shift(self.salt, pkg, fn, k)

    def extra_const(self, pkg: int, fn: int, idx: int) -> int:
        return derive_u64(self.salt, pkg, fn, "extra", idx)

    def assign_extras(self, layout_lines_without_extras: int) -> dict:
        need = self.target_loc - layout_lines_without_extras
        if need < 0:
            raise ValueError(
                f"layout ({layout_lines_without_extras}) already exceeds target LOC "
                f"({self.target_loc}) for scale {self.scale}"
            )
        base, rem = divmod(need, self.function_count)
        for i in range(self.function_count):
            self.extras_count[i] = base + (1 if i < rem else 0)
        return {
            "layout_lines_without_extras": layout_lines_without_extras,
            "extra_statement_lines": need,
            "extras_min_per_function": base,
            "extras_plus_one_functions": rem,
            "extras_max_per_function": base + (1 if rem else 0),
        }

    def eval_function(self, pkg: int, fn: int, a: int, b: int) -> int:
        a &= MASK64
        b &= MASK64
        x = (a ^ b) & MASK64
        y = (b + self.c0(pkg, fn)) & MASK64
        for k in range(ROUNDS):
            x = (x * self.round_mul(pkg, fn, k) + y) & MASK64
            y = (y ^ (x >> self.round_shift(pkg, fn, k))) & MASK64
            x = (x + y) & MASK64
        for idx in range(self.extras_count[self.global_fn(pkg, fn)]):
            x = (x + self.extra_const(pkg, fn, idx)) & MASK64
        return (x ^ y) & MASK64

    def eval_entry(self, pkg: int, a: int, b: int) -> int:
        v = ((a & MASK64) ^ (b & MASK64)) & MASK64
        v = (v + self.eval_function(pkg, 0, a, b)) & MASK64
        if pkg > 0:
            v ^= self.eval_entry(pkg - 1, b, v)
        return v & MASK64

    def expected_value(self) -> int:
        return self.eval_entry(PACKAGES - 1, 1, 2)


def chemical_function(plan: Plan, pkg: int, fn: int) -> str:
    name = function_names(pkg, fn)
    lines = [
        f"public func {name}(a : u64, b : u64) : u64 {{",
        "    var x : u64 = a ^ b",
        f"    var y : u64 = b + {plan.c0(pkg, fn)}u64",
    ]
    for k in range(ROUNDS):
        lines.append(f"    x = x * {plan.round_mul(pkg, fn, k)}u64 + y")
        lines.append(f"    y = y ^ (x >> {plan.round_shift(pkg, fn, k)})")
        lines.append("    x = x + y")
    for idx in range(plan.extras_count[plan.global_fn(pkg, fn)]):
        lines.append(f"    x = x + {plan.extra_const(pkg, fn, idx)}u64")
    lines.append("    return x ^ y")
    lines.append("}")
    assert len(lines) == 50 + plan.extras_count[plan.global_fn(pkg, fn)]
    return "\n".join(lines)


def rust_function(plan: Plan, pkg: int, fn: int) -> str:
    name = function_names(pkg, fn)
    lines = [
        f"pub fn {name}(a: u64, b: u64) -> u64 {{",
        "    let mut x: u64 = a ^ b;",
        f"    let mut y: u64 = b.wrapping_add({plan.c0(pkg, fn)});",
    ]
    for k in range(ROUNDS):
        lines.append(f"    x = x.wrapping_mul({plan.round_mul(pkg, fn, k)}).wrapping_add(y);")
        lines.append(f"    y = y ^ (x >> {plan.round_shift(pkg, fn, k)});")
        lines.append("    x = x.wrapping_add(y);")
    for idx in range(plan.extras_count[plan.global_fn(pkg, fn)]):
        lines.append(f"    x = x.wrapping_add({plan.extra_const(pkg, fn, idx)});")
    lines.append("    return x ^ y;")
    lines.append("}")
    assert len(lines) == 50 + plan.extras_count[plan.global_fn(pkg, fn)]
    return "\n".join(lines)


def chemical_entry_text(plan: Plan, pkg: int) -> str:
    name = entry_name(pkg)
    prev = pkg - 1
    lines = [
        f"// compile-scale chemical pkg={pkg:02d} entry salt={plan.salt}",
        f"public func {name}(a : u64, b : u64) : u64 {{",
        "    var v : u64 = a ^ b",
        f"    v = v + {function_names(pkg, 0)}(a, b)",
    ]
    if pkg > 0:
        lines.append(f"    v = v ^ {entry_name(prev)}(b, v)")
    lines.append("    return v")
    lines.append("}")
    return "\n".join(lines)


def rust_entry_block(plan: Plan, pkg: int) -> list[str]:
    name = entry_name(pkg)
    prev = pkg - 1
    lines = [
        f"pub fn {name}(a: u64, b: u64) -> u64 {{",
        "    let mut v: u64 = a ^ b;",
        f"    v = v.wrapping_add(f_00::{function_names(pkg, 0)}(a, b));",
    ]
    if pkg > 0:
        lines.append(f"    v = v ^ pkg_{prev:02d}::{entry_name(prev)}(b, v);")
    lines.append("    return v;")
    lines.append("}")
    return lines


def count_nonblank(text: str) -> int:
    return sum(1 for line in text.splitlines() if line.strip())


def count_files_nonblank(root: Path, suffix: str, exclude_manifest: bool = True) -> tuple[int, int, dict]:
    per_file = {}
    total = 0
    total_all = 0
    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        if exclude_manifest and p.name == "manifest.json":
            continue
        rel = p.relative_to(root).as_posix()
        if p.suffix != suffix:
            continue
        text = p.read_text(encoding="utf-8")
        nb = count_nonblank(text)
        lines = len(text.splitlines())
        per_file[rel] = {"non_blank": nb, "lines": lines, "sha256": sha256_bytes(text.encode())}
        total += nb
        total_all += lines
    return total, total_all, per_file


def render_chemical(plan: Plan, out: Path) -> None:
    (out / "app" / "src").mkdir(parents=True, exist_ok=True)
    (out / "app" / "chemical.mod").write_text(
        'application app\nsource "src"\nimport std\nimport "../pkg_49"\n', encoding="utf-8"
    )
    (out / "app" / "src" / "main.ch").write_text(
        f"// compile-scale chemical app salt={plan.salt}\n"
        "public func main() : int {\n"
        "    println(`${pkg_49_entry(1, 2)}`)\n"
        "    return 0\n"
        "}\n",
        encoding="utf-8",
    )
    for pkg in range(plan.packages):
        pdir = out / f"pkg_{pkg:02d}"
        (pdir / "src").mkdir(parents=True, exist_ok=True)
        mod_lines = [f"module pkg_{pkg:02d}", 'source "src"']
        if pkg > 0:
            mod_lines.append(f'import "../pkg_{pkg - 1:02d}"')
        (pdir / "chemical.mod").write_text("\n".join(mod_lines) + "\n", encoding="utf-8")
        (pdir / "src" / "entry.ch").write_text(chemical_entry_text(plan, pkg) + "\n", encoding="utf-8")
        for fi in range(plan.files_per_package):
            start = fi * plan.funcs_per_file
            funcs = [chemical_function(plan, pkg, fn) for fn in range(start, start + plan.funcs_per_file)]
            header = (
                f"// compile-scale chemical pkg={pkg:02d} file={fi:02d} "
                f"salt={plan.salt} functions={plan.funcs_per_file}"
            )
            text = header + "\n" + "\n\n".join(funcs) + "\n"
            (pdir / "src" / f"f_{fi:02d}.ch").write_text(text, encoding="utf-8")


def rust_base_layout_lines(plan: Plan) -> int:
    """Count non-blank .rs lines with zero extras."""
    # app/src/main.rs: header + fn main / println / }
    total = 4
    for pkg in range(plan.packages):
        # lib.rs: header + allow + mod declarations + entry block
        total += 2 + plan.files_per_package + (5 if pkg == 0 else 6)
        # each f_NN.rs: header line + base 50-line functions
        total += plan.files_per_package * 1
        total += plan.funcs_per_package * 50
    return total


def chemical_base_layout_lines(plan: Plan) -> int:
    # app/src/main.ch: header + public func / println / return / }
    total = 5
    for pkg in range(plan.packages):
        # entry.ch: header + entry function body (pkg0 has no prev call)
        total += 1 + (5 if pkg == 0 else 6)
        total += plan.files_per_package * 1  # file header lines
        total += plan.funcs_per_package * 50
    return total


def render_rust(plan: Plan, out: Path) -> None:
    members = ['"app"'] + [f'"pkg_{p:02d}"' for p in range(plan.packages)]
    (out / "Cargo.toml").write_text(
        "[workspace]\n"
        f"members = [{', '.join(members)}]\n"
        'resolver = "2"\n',
        encoding="utf-8",
    )
    (out / "app" / "src").mkdir(parents=True, exist_ok=True)
    (out / "app" / "Cargo.toml").write_text(
        "[package]\nname = \"app\"\nversion = \"0.0.1\"\nedition = \"2021\"\n\n"
        "[[bin]]\nname = \"app\"\npath = \"src/main.rs\"\n\n"
        "[dependencies]\npkg_49 = { path = \"../pkg_49\" }\n",
        encoding="utf-8",
    )
    (out / "app" / "src" / "main.rs").write_text(
        f"// compile-scale rust app salt={plan.salt}\n"
        "fn main() {\n"
        "    println!(\"{}\", pkg_49::pkg_49_entry(1, 2));\n"
        "}\n",
        encoding="utf-8",
    )
    for pkg in range(plan.packages):
        pdir = out / f"pkg_{pkg:02d}"
        (pdir / "src").mkdir(parents=True, exist_ok=True)
        cargo = [
            "[package]",
            f'name = "pkg_{pkg:02d}"',
            'version = "0.0.1"',
            'edition = "2021"',
            "",
            "[lib]",
            'path = "src/lib.rs"',
        ]
        if pkg > 0:
            cargo += ["", "[dependencies]", f'pkg_{pkg - 1:02d} = {{ path = "../pkg_{pkg - 1:02d}" }}']
        (pdir / "Cargo.toml").write_text("\n".join(cargo) + "\n", encoding="utf-8")
        lib_lines = [
            f"// compile-scale rust pkg={pkg:02d} salt={plan.salt}",
            "#![allow(dead_code)]",
        ]
        lib_lines += [f"mod f_{fi:02d};" for fi in range(plan.files_per_package)]
        lib_lines += rust_entry_block(plan, pkg)
        (pdir / "src" / "lib.rs").write_text("\n".join(lib_lines) + "\n", encoding="utf-8")
        for fi in range(plan.files_per_package):
            start = fi * plan.funcs_per_file
            funcs = [rust_function(plan, pkg, fn) for fn in range(start, start + plan.funcs_per_file)]
            header = (
                f"// compile-scale rust pkg={pkg:02d} file={fi:02d} "
                f"salt={plan.salt} functions={plan.funcs_per_file}"
            )
            text = header + "\n" + "\n\n".join(funcs) + "\n"
            (pdir / "src" / f"f_{fi:02d}.rs").write_text(text, encoding="utf-8")


def tree_hash(root: Path, exclude: set[str] | None = None) -> str:
    exclude = exclude or set()
    h = hashlib.sha256()
    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(root).as_posix()
        if rel in exclude:
            continue
        h.update(rel.encode())
        h.update(b"\0")
        h.update(sha256_file(p).encode())
        h.update(b"\n")
    return h.hexdigest()


def generate(language: str, scale: str, salt: str, out: Path, force: bool = False) -> dict:
    if language not in ("chemical", "rust"):
        raise SystemExit(f"unsupported language {language!r}; Go is unavailable on this host and not generated")
    if scale not in SCALES:
        raise SystemExit(f"unknown scale {scale!r}")
    if out.exists():
        if any(out.iterdir()) and not force:
            raise SystemExit(f"output directory not empty: {out} (pass --force to replace)")
        if force:
            shutil.rmtree(out)
    out.mkdir(parents=True, exist_ok=True)
    plan = Plan(scale, salt)
    # First render once with zero extras to measure exact layout overhead.
    # We compute overhead directly (same as renderer) and assert against a probe.
    if language == "chemical":
        base = chemical_base_layout_lines(plan)
    else:
        base = rust_base_layout_lines(plan)
    layout_info = plan.assign_extras(base)
    if language == "chemical":
        render_chemical(plan, out)
        suffix = ".ch"
    else:
        render_rust(plan, out)
        suffix = ".rs"
    loc, total_lines, per_file = count_files_nonblank(out, suffix)
    if loc != plan.target_loc:
        raise SystemExit(
            f"internal LOC mismatch for {language}/{scale}: got {loc}, expected {plan.target_loc} "
            f"(layout estimated {base}, extra lines {layout_info['extra_statement_lines']})"
        )
    expected = plan.expected_value()
    expected_stdout = f"{expected}\n"
    generator_path = Path(__file__).resolve()
    manifest = {
        "schema": SCHEMA,
        "language": language,
        "scale": scale,
        "salt": salt,
        "packages": plan.packages,
        "chain": "pkg_00 <- pkg_01 <- ... <- pkg_49 <- app (app imports pkg_49)",
        "package_names": [f"pkg_{p:02d}" for p in range(plan.packages)],
        "files_per_package": plan.files_per_package,
        "functions_per_package": plan.funcs_per_package,
        "functions_per_file": plan.funcs_per_file,
        "function_count": plan.function_count,
        "rounds_per_function": ROUNDS,
        "extra_statement_lines": layout_info["extra_statement_lines"],
        "extras_min_per_function": layout_info["extras_min_per_function"],
        "extras_max_per_function": layout_info["extras_max_per_function"],
        "non_blank_loc": loc,
        "total_source_lines": total_lines,
        "counted_source_glob": f"**/*{suffix}",
        "source_tree_sha256": tree_hash(out, exclude={"manifest.json"}),
        "source_files_sha256": {rel: meta["sha256"] for rel, meta in per_file.items()},
        "generator": {
            "path": "bench/competitive/suites/compile-scale/generator.py",
            "bytes": generator_path.stat().st_size,
            "sha256": sha256_file(generator_path),
        },
        "edit_targets": {
            "leaf_package": "pkg_49",
            "leaf_file_relative": {
                "chemical": "pkg_49/src/f_00.ch",
                "rust": "pkg_49/src/f_00.rs",
            }[language],
            "mid_package": "pkg_25",
            "mid_file_relative": {
                "chemical": "pkg_25/src/f_00.ch",
                "rust": "pkg_25/src/f_00.rs",
            }[language],
            "leaf_function": "pkg_49_fn_0000",
            "mid_function": "pkg_25_fn_0000",
            "signature_package": "pkg_25",
            "signature_entry": "pkg_25_entry",
            "entry_relative": {
                "chemical": "pkg_25/src/entry.ch",
                "rust": "pkg_25/src/lib.rs",
            }[language],
            "app_relative": {
                "chemical": "app/src/main.ch",
                "rust": "app/src/main.rs",
            }[language],
            "root_entry_relative": {
                "chemical": "app/chemical.mod",
                "rust": "Cargo.toml",
            }[language],
        },
        "expected_result_u64": str(expected),
        "expected_stdout": expected_stdout,
        "expected_stdout_sha256": sha256_bytes(expected_stdout.encode()),
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    manifest["manifest_sha256"] = sha256_file(out / "manifest.json")
    return manifest


def locate_root(script: Path) -> Path:
    # chemical/bench/competitive/suites/compile-scale/generator.py -> chemical repo root
    return script.parents[4]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--language", choices=["chemical", "rust"], default="chemical")
    ap.add_argument("--scale", choices=list(SCALES), default="small")
    ap.add_argument("--salt", default="compile-scale-v1")
    ap.add_argument("--out", required=True)
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--print-json", action="store_true")
    ns = ap.parse_args(argv)
    m = generate(ns.language, ns.scale, ns.salt, Path(ns.out), ns.force)
    if ns.print_json:
        print(json.dumps(m, indent=2, sort_keys=True))
    else:
        print(
            f"generated {m['language']}/{m['scale']}: packages={m['packages']} "
            f"functions={m['function_count']} non_blank_loc={m['non_blank_loc']} "
            f"source_tree_sha256={m['source_tree_sha256']} "
            f"expected_stdout_sha256={m['expected_stdout_sha256']}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
